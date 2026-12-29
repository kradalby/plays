[CmdletBinding(SupportsShouldProcess)]
param()

function Test-ICloudPasswordApp {
    $app = Get-AppxPackage -Name AppleInc.iCloud
    if (!$app -or $app.PackageFamilyName -ne 'AppleInc.iCloud_nzyj5cx40ttqa' -or $app.Status -ne 'Ok') {
        return $false
    }
    $manifest = $app | Get-AppxPackageManifest
    return ($manifest.Package.Applications.Application.Id -contains 'iCloudPasswords')
}

$Ansible.Changed = !(Test-ICloudPasswordApp)
if (!$Ansible.Changed) { return }

$winget = Get-Command winget.exe -CommandType Application -ErrorAction SilentlyContinue
if (!$winget) {
    throw 'Install or update Microsoft App Installer for the connected Windows user to enable WinGet.'
}
if ($Ansible.CheckMode) { return }

& $winget.Source install --id 9PKTQ5699M62 --source msstore --silent --disable-interactivity --accept-package-agreements --accept-source-agreements
if ($LASTEXITCODE -ne 0) { throw "WinGet failed to install iCloud ($LASTEXITCODE)" }
if (!(Test-ICloudPasswordApp)) { throw 'Windows did not register a compatible iCloud package for this user.' }
