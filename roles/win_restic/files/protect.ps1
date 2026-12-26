[CmdletBinding(SupportsShouldProcess)]
param([string]$Directory, [string[]]$Sources, [string[]]$Excludes)
$Ansible.Changed = $false
foreach ($path in $Sources) {
    if ($path -notmatch '^[A-Za-z]:\\' -or !(Test-Path -LiteralPath $path -PathType Container)) {
        throw "Missing or non-local backup directory: $path"
    }
}
foreach ($line in ($Sources + $Excludes)) {
    if ($line -match '[\r\n]') { throw 'Each backup path or exclusion must occupy one line' }
}
# The scheduled task reads these files as SYSTEM. Only administrators may change them.
$acl = New-Object System.Security.AccessControl.DirectorySecurity
$acl.SetSecurityDescriptorSddlForm('D:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)')
if (!(Test-Path -LiteralPath $Directory)) {
    $Ansible.Changed = $true
    if ($Ansible.CheckMode) { return }
    [IO.Directory]::CreateDirectory($Directory, $acl) | Out-Null
}
foreach ($name in '.', 'password', 'sources', 'excludes') {
    $path = Join-Path $Directory $name
    if (!(Test-Path -LiteralPath $path)) { continue }
    if ((Get-Item -LiteralPath $path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "Refusing linked backup path: $path"
    }
    if ($name -eq '.') {
        foreach ($entry in (Get-ChildItem -LiteralPath $path -Force)) {
            if ($entry.PSIsContainer -or $entry.Name -notin 'password','sources','excludes') {
                throw 'Restic needs a dedicated configuration directory'
            }
        }
    }
    $current = Get-Acl -LiteralPath $path
    $desired = $acl
    if ($name -ne '.') {
        # New files inherit the protected directory rules.
        if (!$current.AreAccessRulesProtected -and !($current.Access | Where-Object { !$_.IsInherited })) { continue }
        $desired = New-Object System.Security.AccessControl.FileSecurity
        $desired.SetSecurityDescriptorSddlForm('D:P(A;;FA;;;SY)(A;;FA;;;BA)')
    }
    if ($current.GetSecurityDescriptorSddlForm('Access') -ne $desired.GetSecurityDescriptorSddlForm('Access')) {
        $Ansible.Changed = $true
        if (!$Ansible.CheckMode) { Set-Acl -LiteralPath $path -AclObject $desired }
    }
}
