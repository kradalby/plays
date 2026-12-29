$ErrorActionPreference = 'Stop'
$root = "$PSScriptRoot/../.."
$inline = Get-ChildItem "$root/roles" -Recurse -Filter *.yaml | Select-String '^\s+script:'
if ($inline) { throw "Move inline PowerShell to a file, where these checks see it: $inline" }
$scripts = Get-ChildItem "$root/roles" -Recurse -Filter *.ps1
if (!$scripts) { throw 'Found no scripts to analyze' }
# Rule threads race and crash at random: PowerShell/PSScriptAnalyzer#1708.
# Retry only that crash. Findings never throw.
for ($attempt = 1; ; $attempt++) {
    try {
        $findings = $scripts | Invoke-ScriptAnalyzer -Settings "$root/PSScriptAnalyzerSettings.psd1"
        break
    } catch [System.NullReferenceException] {
        if ($attempt -eq 5) { throw }
    }
}
$findings | Format-Table -Wrap ScriptName, Line, RuleName, Message | Out-String -Width 200
if ($findings) { exit 1 }
