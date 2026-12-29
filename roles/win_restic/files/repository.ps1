[CmdletBinding(SupportsShouldProcess)]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPlainTextForPassword', 'PasswordFile', Justification = 'A path, not the password')]
param([string]$Executable, [string]$Repository, [string]$PasswordFile, [SecureString]$Password, [bool]$Initialize)
$Ansible.Changed = $false
if ($Ansible.CheckMode) {
    if (!(Test-Path -LiteralPath $PasswordFile -PathType Leaf)) {
        $Ansible.Changed = $true
        $Ansible.Result = 'First apply requires WIN_RESTIC_PASSWORD or a vaulted win_restic_password'
    }
    return
}
Remove-Item Env:\RESTIC_PASSWORD, Env:\RESTIC_PASSWORD_FILE, Env:\RESTIC_PASSWORD_COMMAND -ErrorAction SilentlyContinue
try {
    if ($null -ne $Password) {
        $env:RESTIC_PASSWORD = [Net.NetworkCredential]::new('', $Password).Password
        if ($env:RESTIC_PASSWORD -match '[\r\n]' -or !$env:RESTIC_PASSWORD.Trim()) {
            throw 'Restic needs a non-empty single-line password'
        }
    } elseif (Test-Path -LiteralPath $PasswordFile -PathType Leaf) {
        $env:RESTIC_PASSWORD_FILE = $PasswordFile
    } else {
        throw 'Supply WIN_RESTIC_PASSWORD or a vaulted win_restic_password for initial setup or recovery'
    }
    # An authentication or network failure must never trigger initialization.
    if ($Initialize) {
        try {
            Invoke-WebRequest -UseBasicParsing -Uri ($Repository.Substring(5) + 'config') -TimeoutSec 30 -MaximumRedirection 0 | Out-Null
        } catch {
            if ($_.Exception.Response.StatusCode -ne 404) { throw }
            & $Executable --repo $Repository init
            if ($LASTEXITCODE -ne 0) { throw 'Restic initialization failed' }
            $Ansible.Changed = $true
        }
    }
    & $Executable --repo $Repository --no-lock cat config | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Unable to open the Restic repository' }
} finally {
    Remove-Item Env:\RESTIC_PASSWORD, Env:\RESTIC_PASSWORD_FILE -ErrorAction SilentlyContinue
}
