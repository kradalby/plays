[CmdletBinding(SupportsShouldProcess)]
param()
$exe = "$env:ProgramFiles\TailRemote\TailRemote.exe"
function Test-DirectNetwork {
    $status = & $exe status | Out-String -Stream
    if ($LASTEXITCODE -ne 0) { throw "TailRemote status failed ($LASTEXITCODE)" }
    if ($status -match '^Direct:\s+disabled\s*$') { return $false }
    if ($status -match '^Direct:\s+enabled\b') { return $true }
    throw 'Unknown TailRemote network state'
}
$Ansible.Changed = Test-DirectNetwork
if ($Ansible.Changed -and !$Ansible.CheckMode) {
    & $exe direct off | Out-Null
    if ($LASTEXITCODE -ne 0 -or (Test-DirectNetwork)) { throw 'Direct Network remains enabled' }
}
