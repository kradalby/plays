# Runs the role scripts on Linux with the Windows commands replaced.
BeforeAll {
    # State for the fakes. Inside a role script, $script: is that script's own scope.
    $Fake = @{}
    function Invoke-RoleScript {
        param([string]$Path, [hashtable]$Parameters = @{}, [switch]$CheckMode)
        # win_powershell provides $Ansible and applies error_action the same way.
        $Ansible = [pscustomobject]@{ Changed = $true; CheckMode = [bool]$CheckMode; Result = $null }
        $ErrorActionPreference = 'Stop'
        & "$PSScriptRoot/../../roles/$Path" @Parameters | Out-Null
        return $Ansible
    }
    function Set-FakeProgram {
        param([string]$Path, [string]$Body)
        New-Item -ItemType Directory -Force -Path (Split-Path $Path) | Out-Null
        Set-Content -LiteralPath $Path -Value "#!/bin/sh`n$Body"
        chmod +x $Path
    }
}

Describe 'win_restic repository' {
    BeforeAll {
        function New-HttpError {
            param([int]$Status)
            $response = [Net.Http.HttpResponseMessage]::new($Status)
            return [Microsoft.PowerShell.Commands.HttpResponseException]::new("HTTP $Status", $response)
        }
        function Invoke-FakeRestic {
            $Fake.resticCalls += , "$args"
            $Fake.resticPassword = $env:RESTIC_PASSWORD
            $global:LASTEXITCODE = $Fake.resticExit
        }
        $script:script = 'win_restic/files/repository.ps1'
    }
    BeforeEach {
        $Fake.resticCalls = @()
        $Fake.resticExit = 0
        $script:options = @{
            Executable = 'Invoke-FakeRestic'
            Repository = 'rest:http://backup.example/repo/'
            PasswordFile = "$TestDrive/missing"
            Password = ConvertTo-SecureString 'correct horse' -AsPlainText -Force
            Initialize = $true
        }
    }

    It 'initializes only when the server says the repository is missing' {
        Mock Invoke-WebRequest { throw (New-HttpError 404) }
        (Invoke-RoleScript $script:script $script:options).Changed | Should -BeTrue
        $Fake.resticCalls[0] | Should -BeLike '*init'
        Should -Invoke Invoke-WebRequest -ParameterFilter { $Uri -eq 'http://backup.example/repo/config' }
    }
    It 'never initializes after HTTP <_>' -ForEach 401, 403, 500 {
        $status = $_
        Mock Invoke-WebRequest { throw (New-HttpError $status) }
        { Invoke-RoleScript $script:script $script:options } | Should -Throw
        $Fake.resticCalls | Should -BeNullOrEmpty
    }
    It 'never initializes after a network failure' {
        Mock Invoke-WebRequest { throw 'connection refused' }
        { Invoke-RoleScript $script:script $script:options } | Should -Throw 'connection refused'
        $Fake.resticCalls | Should -BeNullOrEmpty
    }
    It 'keeps an existing repository' {
        Mock Invoke-WebRequest { }
        (Invoke-RoleScript $script:script $script:options).Changed | Should -BeFalse
        $Fake.resticCalls | Should -HaveCount 1
        $Fake.resticCalls[0] | Should -BeLike '*cat config'
    }
    It 'passes the password to restic and then clears it' {
        Mock Invoke-WebRequest { }
        Invoke-RoleScript $script:script $script:options
        $Fake.resticPassword | Should -Be 'correct horse'
        $env:RESTIC_PASSWORD | Should -BeNullOrEmpty
    }
    It 'clears the password when restic cannot open the repository' {
        Mock Invoke-WebRequest { }
        $Fake.resticExit = 1
        { Invoke-RoleScript $script:script $script:options } | Should -Throw 'Unable to open*'
        $env:RESTIC_PASSWORD | Should -BeNullOrEmpty
    }
    It 'requires a password or a password file' {
        $script:options.Password = $null
        { Invoke-RoleScript $script:script $script:options } | Should -Throw 'Supply WIN_RESTIC_PASSWORD*'
    }
    It 'contacts nothing in check mode' {
        Mock Invoke-WebRequest { }
        (Invoke-RoleScript $script:script $script:options -CheckMode).Changed | Should -BeTrue
        $Fake.resticCalls | Should -BeNullOrEmpty
        Should -Not -Invoke Invoke-WebRequest
    }
}

# The access rules need Windows, so only the validation before them runs here.
Describe 'win_restic protect' {
    BeforeAll { $script:script = 'win_restic/files/protect.ps1' }

    It 'rejects <_>' -ForEach '\\server\share', 'relative', 'C:\missing' {
        Mock Test-Path { $LiteralPath -ne 'C:\missing' }
        { Invoke-RoleScript $script:script @{ Directory = 'C:\x'; Sources = @($_); Excludes = @() } } |
            Should -Throw 'Missing or non-local backup directory*'
    }
    It 'rejects a line break in an exclusion' {
        Mock Test-Path { $true }
        { Invoke-RoleScript $script:script @{ Directory = 'C:\x'; Sources = @('C:\a'); Excludes = @("a`nb") } } |
            Should -Throw '*must occupy one line'
    }
}

Describe 'win_icloud_passwords install' {
    BeforeAll {
        function Get-AppxPackage { param($Name) }
        function Get-AppxPackageManifest { param([Parameter(ValueFromPipeline)]$Package) }
        function Invoke-FakeWinget {
            $Fake.wingetCalls++
            $Fake.installed = $Fake.wingetInstalls
            $global:LASTEXITCODE = $Fake.wingetExit
        }
        $script:script = 'win_icloud_passwords/files/install.ps1'
    }
    BeforeEach {
        $Fake.installed = $false
        $Fake.wingetCalls = 0
        $Fake.wingetExit = 0
        $Fake.wingetInstalls = $true
        Mock Get-AppxPackage {
            if ($Fake.installed) {
                [pscustomobject]@{ PackageFamilyName = 'AppleInc.iCloud_nzyj5cx40ttqa'; Status = 'Ok' }
            }
        }
        Mock Get-AppxPackageManifest {
            [pscustomobject]@{ Package = @{ Applications = @{ Application = @(@{ Id = 'iCloud' }, @{ Id = 'iCloudPasswords' }) } } }
        }
        Mock Get-Command { [pscustomobject]@{ Source = 'Invoke-FakeWinget' } } -ParameterFilter { $Name -eq 'winget.exe' }
    }

    It 'changes nothing when installed' {
        $Fake.installed = $true
        (Invoke-RoleScript $script:script).Changed | Should -BeFalse
        $Fake.wingetCalls | Should -Be 0
    }
    It 'installs when missing' {
        (Invoke-RoleScript $script:script).Changed | Should -BeTrue
        $Fake.wingetCalls | Should -Be 1
    }
    It 'only reports in check mode' {
        (Invoke-RoleScript $script:script -CheckMode).Changed | Should -BeTrue
        $Fake.wingetCalls | Should -Be 0
    }
    It 'fails when WinGet fails' {
        $Fake.wingetExit = 5
        { Invoke-RoleScript $script:script } | Should -Throw '*(5)'
    }
    It 'fails when Windows does not register the app' {
        $Fake.wingetInstalls = $false
        { Invoke-RoleScript $script:script } | Should -Throw 'Windows did not register*'
    }
}

Describe 'win_ssh login policy' {
    BeforeAll {
        $script:script = 'win_ssh/files/login_policy.ps1'
        $script:systemRoot = $env:SystemRoot
        $env:SystemRoot = "$TestDrive"
        function Set-FakeSshd {
            param([string]$Body)
            Set-FakeProgram "$TestDrive/System32/OpenSSH/sshd.exe" $Body
        }
    }
    AfterAll { $env:SystemRoot = $script:systemRoot }

    It 'accepts key-only login' {
        Set-FakeSshd "echo 'passwordauthentication no'; echo 'pubkeyauthentication yes'"
        (Invoke-RoleScript $script:script).Changed | Should -BeFalse
    }
    It 'stops on <_>' -ForEach @(
        "echo 'passwordauthentication yes'; echo 'pubkeyauthentication yes'"
        "echo 'passwordauthentication no'; echo 'pubkeyauthentication no'"
        "echo 'passwordauthentication no'; echo 'pubkeyauthentication yes'; exit 1"
    ) {
        Set-FakeSshd $_
        { Invoke-RoleScript $script:script } | Should -Throw 'Verify sshd configuration*'
    }
}

Describe 'win_tailremote direct network' {
    BeforeAll {
        $script:script = 'win_tailremote/files/direct_network.ps1'
        $script:programFiles = $env:ProgramFiles
        $env:ProgramFiles = "$TestDrive"
        # "direct off" writes $After, so a test can make the change fail.
        function Set-FakeTailRemote {
            param([string]$Before, [string]$After)
            Set-Content "$TestDrive/state" "Direct:   $Before"
            Set-FakeProgram "$TestDrive/TailRemote/TailRemote.exe" @"
if [ "`$1" = direct ]; then echo "Direct:   $After" > '$TestDrive/state'; else cat '$TestDrive/state'; fi
"@
        }
    }
    AfterAll { $env:ProgramFiles = $script:programFiles }

    It 'leaves a disabled network alone' {
        Set-FakeTailRemote 'disabled' 'unused'
        (Invoke-RoleScript $script:script).Changed | Should -BeFalse
    }
    It 'disables an enabled network' {
        Set-FakeTailRemote 'enabled (port 1)' 'disabled'
        (Invoke-RoleScript $script:script).Changed | Should -BeTrue
        Get-Content "$TestDrive/state" | Should -Be 'Direct:   disabled'
    }
    It 'only reports in check mode' {
        Set-FakeTailRemote 'enabled' 'disabled'
        (Invoke-RoleScript $script:script -CheckMode).Changed | Should -BeTrue
        Get-Content "$TestDrive/state" | Should -Be 'Direct:   enabled'
    }
    It 'fails when the network stays enabled' {
        Set-FakeTailRemote 'enabled' 'enabled'
        { Invoke-RoleScript $script:script } | Should -Throw 'Direct Network remains enabled'
    }
    It 'fails on unknown status text' {
        Set-FakeTailRemote 'perhaps' 'disabled'
        { Invoke-RoleScript $script:script } | Should -Throw 'Unknown TailRemote network state'
    }
}

Describe 'win_consumer_esu enroll' {
    BeforeAll { $script:script = 'win_consumer_esu/files/enroll.ps1' }
    BeforeEach {
        $Fake.build = '19045'
        $Fake.eligibility = 2
        Mock Get-ItemProperty {
            [pscustomobject]@{ CurrentBuild = $Fake.build; UBR = 6100; EditionID = 'Core' }
        } -ParameterFilter { "$Path" -like 'HKLM:*' }
        Mock Get-ItemProperty {
            [pscustomobject]@{ ESUEligibility = $Fake.eligibility; ESUEligibilityResult = 1 }
        } -ParameterFilter { "$LiteralPath" -like 'HKCU:*' }
        Mock Invoke-WebRequest { Set-Content -LiteralPath $OutFile 'tampered' }
        $env:TEMP = "$TestDrive"
    }

    It 'reports eligibility <Eligibility> as <Expected>' -ForEach @(
        @{ Eligibility = 3; Expected = 'Already enrolled' }
        @{ Eligibility = 2; Expected = 'Enrollment not confirmed' }
    ) {
        $Fake.eligibility = $Eligibility
        $result = Invoke-RoleScript $script:script @{ Mode = 'audit' }
        $result.Result | Should -Be $Expected
        $result.Changed | Should -BeFalse
    }
    It 'skips the audit on Windows 11' {
        $Fake.build = '26100'
        (Invoke-RoleScript $script:script @{ Mode = 'audit' }).Result | Should -Be 'Not applicable'
    }
    It 'refuses to enroll on Windows 11' {
        $Fake.build = '26100'
        { Invoke-RoleScript $script:script @{ Mode = 'enroll' } } | Should -Throw 'Requires an eligible*'
    }
    It 'refuses to enroll before Windows confirms eligibility' {
        $Fake.eligibility = 1
        { Invoke-RoleScript $script:script @{ Mode = 'enroll' } } | Should -Throw 'Windows has not confirmed*'
    }
    It 'downloads nothing in check mode' {
        (Invoke-RoleScript $script:script @{ Mode = 'enroll' } -CheckMode).Result | Should -Be 'Would enroll'
        Should -Not -Invoke Invoke-WebRequest
    }
    It 'rejects and removes a changed download' {
        { Invoke-RoleScript $script:script @{ Mode = 'enroll' } } | Should -Throw 'ConsumerESU checksum mismatch'
        Get-ChildItem $TestDrive -Filter *.ps1 | Should -BeNullOrEmpty
    }
}
