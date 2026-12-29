[CmdletBinding(SupportsShouldProcess)]
param([ValidateSet('audit', 'enroll')][string]$Mode)
$Ansible.Changed = $false
$os = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$key = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Windows\ConsumerESU'
function Test-Enrollment {
    $state = Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue
    return ($state.ESUEligibilityResult -eq 1 -and $state.ESUEligibility -in 3,5,11,12)
}
if ($os.CurrentBuild -ne '19045' -or $os.UBR -lt 6036 -or
    $os.EditionID -notin 'Core','CoreSingleLanguage','Professional','ProfessionalEducation','ProfessionalWorkstation') {
    if ($Mode -eq 'enroll') { throw 'Requires an eligible Windows 10 22H2 consumer device with KB5061087 or later.' }
    $Ansible.Result = 'Not applicable'
    return
}
if (Test-Enrollment) {
    $Ansible.Result = 'Already enrolled'
    return
}
if ($Mode -eq 'audit') {
    $Ansible.Result = 'Enrollment not confirmed'
    return
}
$state = Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue
if ($state.ESUEligibility -ne 2 -or $state.ESUEligibilityResult -ne 1) {
    throw 'Windows has not confirmed eligibility. Check Settings > Windows Update on the laptop.'
}
$Ansible.Changed = $true
if ($Ansible.CheckMode) {
    $Ansible.Result = 'Would enroll'
    return
}
$url = 'https://raw.githubusercontent.com/abbodi1406/ConsumerESU/b1dacac8bb9b934f47ca19af1420cfb1b4fc5421/Consumer_ESU_Enrollment.ps1'
$hash = 'd5f8e5890c49ef3a78372e5b524601d25d0c2c333182a04277e0cc2743220efc'
$file = Join-Path $env:TEMP "$([guid]::NewGuid()).ps1"
try {
    Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $file -TimeoutSec 60
    if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $hash) { throw 'ConsumerESU checksum mismatch' }
    & "$PSHOME\powershell.exe" -NoProfile -NonInteractive -File $file -Local *> $null
    if ($LASTEXITCODE -ne 0 -or !(Test-Enrollment)) { throw 'Consumer ESU enrollment not confirmed by Windows' }
    $Ansible.Result = 'Enrolled'
} finally {
    Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue
}
