param([string]$Executable, [string]$Repository, [SecureString]$Password, [bool]$Initialize)
$Ansible.Changed = $false
try {
    $env:RESTIC_PASSWORD = [Net.NetworkCredential]::new('', $Password).Password
    if ($env:RESTIC_PASSWORD -match '[\r\n]' -or !$env:RESTIC_PASSWORD.Trim()) {
        throw 'Restic needs a non-empty single-line password'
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
    Remove-Item Env:\RESTIC_PASSWORD -ErrorAction SilentlyContinue
}
