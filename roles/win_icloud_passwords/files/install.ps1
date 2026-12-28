[CmdletBinding(SupportsShouldProcess)]
param()

function Test-ICloudPasswords {
    $app = Get-AppxPackage -Name AppleInc.iCloud
    if (!$app) { return $false }
    # Apple first bundled the standalone Passwords app in iCloud 12.5.
    return ($app.PackageFamilyName -eq 'AppleInc.iCloud_nzyj5cx40ttqa' -and
        $app.Status -eq 'Ok' -and [version]$app.Version -ge [version]'12.5.0.0')
}

$Ansible.Changed = !(Test-ICloudPasswords)
if (!$Ansible.Changed) { return }

$winget = Get-Command winget.exe -CommandType Application -ErrorAction SilentlyContinue
if (!$winget) {
    throw 'Install or update Microsoft App Installer for the connected Windows user to enable WinGet.'
}
if ($Ansible.CheckMode) { return }

& $winget.Source install --id 9PKTQ5699M62 --source msstore --silent --disable-interactivity --accept-package-agreements --accept-source-agreements
if ($LASTEXITCODE -ne 0) { throw "WinGet failed to install iCloud ($LASTEXITCODE)" }
if (!(Test-ICloudPasswords)) { throw 'Windows did not register a compatible iCloud package for this user.' }
