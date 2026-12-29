[CmdletBinding(SupportsShouldProcess)]
param()
$Ansible.Changed = $false
$config = & "$env:SystemRoot\System32\OpenSSH\sshd.exe" -T
if ($LASTEXITCODE -ne 0 -or $config -notcontains 'passwordauthentication no' -or
    $config -notcontains 'pubkeyauthentication yes') {
    throw 'Verify sshd configuration and key-only access locally before continuing.'
}
