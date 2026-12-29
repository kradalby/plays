$ErrorActionPreference = 'Stop'
$root = "$PSScriptRoot/../.."
$inline = Get-ChildItem "$root/roles" -Recurse -Filter *.yaml | Select-String '^\s+script:'
if ($inline) { throw "Move inline PowerShell to a file, where these checks see it: $inline" }
$scripts = Get-ChildItem "$root/roles" -Recurse -Filter *.ps1
if (!$scripts) { throw 'Found no scripts to analyze' }
$findings = $scripts | Invoke-ScriptAnalyzer -Settings "$root/PSScriptAnalyzerSettings.psd1"
$findings | Format-Table -Wrap ScriptName, Line, RuleName, Message | Out-String -Width 200
if ($findings) { exit 1 }
