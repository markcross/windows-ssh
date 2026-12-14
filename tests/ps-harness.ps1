# Runs ssh.ps1's own export and import functions on a test file, so their
# output can be compared with scpm's. Needs PowerShell 7 (pwsh) on Linux.
#   pwsh -NoProfile -File tests/ps-harness.ps1 <ssh.ps1> export <ssh-config-menu> <home>
#   pwsh -NoProfile -File tests/ps-harness.ps1 <ssh.ps1> import <ssh config> <home>
# The functions are copied out of ssh.ps1 by name and run in Constrained
# Language Mode, as on a locked-down Windows PC.
param($Script, $Mode, $File, $HomeDir)

$names = @("Read-Config", "Build-MenuItems", "ConvertTo-ConfigHostName", "Get-ConfigHostNameMap",
           "Get-ExportSection", "ConvertTo-EntryLine", "Read-SshConfigFile", "Get-KeyNameFromPath",
           "ConvertFrom-SshConfigBlocks")
$src = @(Get-Content -LiteralPath $Script)
$code = @()
foreach ($n in $names) {
    $start = -1
    for ($i = 0; $i -lt $src.Count; $i++) { if ($src[$i] -match "^function $n \{") { $start = $i; break } }
    if ($start -lt 0) { throw "function $n not found in $Script" }
    for ($i = $start; $i -lt $src.Count; $i++) {
        $code += $src[$i]
        if ($i -gt $start -and $src[$i] -eq "}") { break }
    }
}
foreach ($l in $src) {
    if ($l -match '^\$(Version|ExportStartPrefix|ExportStart|ExportEnd) = ') { $code = @($l) + $code }
}
$tmp = Join-Path ([IO.Path]::GetTempPath()) "ps-harness-$PID.ps1"
Set-Content -LiteralPath $tmp -Value $code

$env:USERPROFILE = $HomeDir
$env:USERNAME = "tester"
$ConfigFile = $File
$ExecutionContext.SessionState.LanguageMode = "ConstrainedLanguage"
. $tmp
Remove-Item -LiteralPath $tmp

if ($Mode -eq "export") {
    Read-Config
    $s = Get-ExportSection
    $s.Lines | Where-Object { $_ -notmatch '^# Exported ' }
} else {
    $parsed = Read-SshConfigFile $File
    $conv = ConvertFrom-SshConfigBlocks $parsed
    foreach ($e in $conv.Entries) {
        if ($e.Sep) { "$($e.Sep)#-#-#-" }
        $e.Line
    }
    "keys: $($parsed.Keys -join ' ')"
    foreach ($s in $parsed.Skipped) { "skipped: $s" }
}
