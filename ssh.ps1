# ssh.ps1 — SSH Key Launcher (with alias support and menu)
# v0.45
# https://github.com/markcross/windows-ssh

#   wt.exe powershell -NoExit -File "C:\Users\you\ssh.ps1"
#   doesn't work

# Version shown in the menu title: 0.<number of the pull request it came
# from>. Every pull request bumps it, even README-only ones, so you can tell
# which change your copy includes.
# Keep the "# vX.XX" line at the top of the file the same.
$Version = "0.45"

$ConfigFile = "$env:USERPROFILE\ssh-config-menu"

# --- Detect if we should add keys ---
$ShouldAddKeys = $false
if ($args.Length -gt 0 -and $args[0].ToLower() -eq 'add') {
    $ShouldAddKeys = $true
}
# `ssh.ps1 keys` opens the key window (what kl launches)
$KeyMode = $args.Length -gt 0 -and $args[0].ToLower() -eq 'keys'

if (-not (Test-Path $ConfigFile)) {
    Write-Host "❌ Config file not found: $ConfigFile"
    exit 1
}

# NOTE: cmdlets only below, no direct .NET calls ([IO.File]::..., New-Object,
# [Console]::...). Corporate machines often run PowerShell in Constrained
# Language Mode, which blocks them.

$BackupCount = 10   # ssh-config-menu.bak.1 (newest) .. .bak.10 (oldest)

# --- Read and parse config ---
# Sets $sshDir, $privateKeys and $hosts (each host remembers its line number in
# the file). Called again after every change made from the menu.
function Read-Config {
    $script:sshDir = ""
    $script:privateKeys = @()
    $script:hosts = @()

    $configLines = @(Get-Content -LiteralPath $ConfigFile)
    for ($lineNo = 0; $lineNo -lt $configLines.Count; $lineNo++) {
        $line = $configLines[$lineNo].Trim()

        if ($line -match '^\s*\.ssh\s*=\s*"(.*?)"') {
            $dir = $Matches[1] -replace '\$env:USERPROFILE', $env:USERPROFILE
            $script:sshDir = $dir.Trim('"')
        }
        # Key line: any other line without a '#' (host lines always have them),
        # so any key file name works, e.g. id_ed25519_work, aws.pem, production_key.
        elseif ($line -ne "" -and $line -notmatch '#' -and $line -notmatch '^\.ssh\s*=') {
            $script:privateKeys += $line
        }
        elseif ($line -ne "" -and $line -notmatch '^#' -and $line -match '^[^#]+(#[^#]+){3,6}$') {
            $script:hosts += @{ Text = $line; LineNo = $lineNo }
        }
    }

    if (-not $script:sshDir) { $script:sshDir = "$env:USERPROFILE\.ssh" }
    $script:sshDir = $script:sshDir.TrimEnd('\')
}

Read-Config

# --- Writing the config, with rotating backups ---
function Get-ConfigEncoding {
    # Write back with the encoding Get-Content read it with:
    # UTF-8 if the file has a UTF-8 BOM, otherwise the Windows default.
    $firstBytes = @(Get-Content -LiteralPath $ConfigFile -Encoding Byte -TotalCount 3 -ErrorAction SilentlyContinue)
    $hasBom = $firstBytes.Count -eq 3 -and $firstBytes[0] -eq 0xEF -and $firstBytes[1] -eq 0xBB -and $firstBytes[2] -eq 0xBF
    if ($hasBom) { return "UTF8" } else { return "Default" }
}

function Backup-Config {
    # .bak.9 -> .bak.10, ..., .bak.1 -> .bak.2, then current file -> .bak.1
    for ($i = $BackupCount - 1; $i -ge 1; $i--) {
        if (Test-Path -LiteralPath "$ConfigFile.bak.$i") {
            Move-Item -LiteralPath "$ConfigFile.bak.$i" -Destination "$ConfigFile.bak.$($i + 1)" -Force
        }
    }
    Copy-Item -LiteralPath $ConfigFile -Destination "$ConfigFile.bak.1" -Force
}

function Write-Config {
    param($lines)
    $encoding = Get-ConfigEncoding
    Backup-Config
    Set-Content -LiteralPath $ConfigFile -Value $lines -Encoding $encoding -ErrorAction Stop
    Read-Config
    Update-ExportIfPresent
}

function Restore-Config {
    # REVERT: put .bak.1 back, then shift the rest up (.bak.2 -> .bak.1, ...),
    # so typing REVERT again steps back one more change.
    $newest = "$ConfigFile.bak.1"
    if (-not (Test-Path -LiteralPath $newest)) {
        Set-Status "❌ No backup to revert to ($newest not found)." Red
        return
    }
    $when = (Get-Item -LiteralPath $newest).LastWriteTime
    Write-Host "`n↩️  Revert ssh-config-menu to the version saved $when ?"
    if (-not (Confirm-YesNo "Revert? (y/N)")) {
        Set-Status "Revert cancelled." DarkGray
        return
    }
    Copy-Item -LiteralPath $newest -Destination $ConfigFile -Force
    Remove-Item -LiteralPath $newest -Force
    for ($i = 2; $i -le $BackupCount; $i++) {
        if (Test-Path -LiteralPath "$ConfigFile.bak.$i") {
            Move-Item -LiteralPath "$ConfigFile.bak.$i" -Destination "$ConfigFile.bak.$($i - 1)" -Force
        }
    }
    Read-Config
    Set-Status "✅ Reverted to the version saved $when." Green
    Update-ExportIfPresent
}

# --- Export to %USERPROFILE%\.ssh\config (export) ---
# Writes the menu's hosts as standard OpenSSH Host blocks into a marked
# section of ~/.ssh/config, so `ssh <name>`, scp, VS Code and sshm work from
# any terminal. ssh-config-menu stays the master: only the section between the
# markers is ever replaced, and once it exists it's refreshed after every
# change made from the menu.
# - Placed at the top: ssh uses the first value it finds for each setting, so
#   these hosts' own User / IdentityFile must come before any `Host *` rules.
# - Ends with `Match all`: anything already in the file after the section
#   that wasn't inside a Host block applies to every host again.
# - Written without a UTF-8 byte-order mark (Windows PowerShell's "UTF8"
#   adds one, which OpenSSH reports as a bad option), using the Windows
#   default encoding Get-Content reads it with.
$SshConfigFile = "$env:USERPROFILE\.ssh\config"
$ExportStartPrefix = "# >>> windows-ssh"
$ExportStart = "# >>> windows-ssh: generated from ssh-config-menu. Change these hosts in the menu; edits here are replaced."
$ExportEnd = "# <<< windows-ssh"

# An alias as a Host name: no spaces or wildcard characters.
function ConvertTo-ConfigHostName {
    param($alias, $fallback)
    $n = ($alias -replace '[^A-Za-z0-9._@-]', '-') -replace '-{2,}', '-'
    $n = $n.Trim('-')
    if (-not $n) { $n = $fallback }
    return $n
}

# Menu alias -> Host name in .ssh\config, computed exactly as the export
# names them (same order, same de-duplication).
function Get-ConfigHostNameMap {
    $map = @{}
    $used = @()
    foreach ($e in @(Build-MenuItems $hosts $sshDir)) {
        if ($e.IsSeparator) { continue }
        $name = ConvertTo-ConfigHostName $e.Alias $e.Host
        $base = $name
        $k = 2
        while ($used -contains $name) { $name = "$base-$k"; $k++ }
        $used += $name
        if ($null -eq $map[$e.Alias]) { $map[$e.Alias] = $name }
    }
    return $map
}

# The -J value for an entry, or "" for none. Follows jump= from entry to
# entry, stopping with an error on a missing alias or a loop.
# - Exported to .ssh\config: just the jump host's Host name. ssh reads that
#   block (its own key, port and any further ProxyJump) from the config.
# - Not exported: the whole chain as user@host[:port], outermost first. ssh
#   then signs in to the jump hosts with your ssh-agent keys.
function Get-JumpSpec {
    param($entry)
    if (-not $entry.Jump) { return "" }
    $items = @(Build-MenuItems $hosts $sshDir | Where-Object { -not $_.IsSeparator })
    $chain = @()
    $seen = @($entry.Alias)
    $cur = $entry
    while ($cur.Jump) {
        $next = $null
        foreach ($i in $items) { if ($i.Alias -eq $cur.Jump) { $next = $i; break } }
        if (-not $next) { throw "jump=$($cur.Jump) on '$($cur.Alias)' isn't the alias of a menu entry" }
        if ($seen -contains $next.Alias) { throw "jump loop: $((@($seen) + $next.Alias) -join ' -> ')" }
        $seen += $next.Alias
        $hop = "$($next.Username)@$($next.Host)"
        if ($next.Port) { $hop += ":$($next.Port)" }
        $chain = @($hop) + $chain
        $cur = $next
    }
    if (Test-ExportPresent) {
        $names = Get-ConfigHostNameMap
        return $names[$entry.Jump]
    }
    return ($chain -join ',')
}

# Extra ssh / scp arguments for an entry's port and jump.
function Get-SshExtraArgs {
    param($entry, [switch]$Scp)
    $a = @()
    if ($entry.Port) {
        if ($Scp) { $a += @("-P", $entry.Port) } else { $a += @("-p", $entry.Port) }
    }
    $j = Get-JumpSpec $entry
    if ($j) { $a += @("-J", $j) }
    return $a
}

function Get-ExportSection {
    $out = @($ExportStart, "# Exported $(Get-Date -Format 'yyyy-MM-dd HH:mm') by windows-ssh v$Version")
    if ($privateKeys.Count -gt 0) { $out += "# windows-ssh: keys $($privateKeys -join ' ')" }
    $standardDir = ($sshDir -eq "$env:USERPROFILE\.ssh")
    $names = Get-ConfigHostNameMap
    $used = @()
    $tag = ""
    $count = 0
    foreach ($e in @(Build-MenuItems $hosts $sshDir)) {
        if ($e.IsSeparator) {
            # "----- Production" -> a comment, and the tag "Production" (sshm's
            # "# Tags:" comment) for the hosts below it; "-----" alone clears it.
            $out += ""
            $out += "# $($e.Alias.Trim())"
            $tag = ($e.Alias.Trim() -replace '^-+', '' -replace '-+$', '').Trim()
            continue
        }
        $name = ConvertTo-ConfigHostName $e.Alias $e.Host
        $base = $name
        $k = 2
        while ($used -contains $name) { $name = "$base-$k"; $k++ }
        $used += $name

        $key = if ($standardDir) { "~/.ssh/$($e.Keyname)" } else { "$sshDir\$($e.Keyname)" }
        if ($key -match '\s') { $key = "`"$key`"" }
        $out += ""
        if ($tag) { $out += "# Tags: $tag" }
        $out += "Host $name"
        if ($name -ne $e.Alias) { $out += "    # windows-ssh: alias $($e.Alias)" }
        $out += "    HostName $($e.Host)"
        $out += "    User $($e.Username)"
        $out += "    IdentityFile $key"
        # An invalid port would stop ssh reading the whole file, so it's left
        # out (the problem comment below says why).
        if ($e.Port -match '^\d{1,5}$' -and [int]$e.Port -ge 1 -and [int]$e.Port -le 65535) { $out += "    Port $($e.Port)" }
        if ($e.Jump) {
            if ($null -ne $names[$e.Jump]) { $out += "    ProxyJump $($names[$e.Jump])" }
            else { $out += "    # windows-ssh: jump=$($e.Jump) isn't the alias of a menu entry" }
        }
        if ($e.Folder) { $out += "    # windows-ssh: folder $($e.Folder)" }
        if ($e.Problem) { $out += "    # windows-ssh: problem: $($e.Problem)" }
        $count++
    }
    $out += ""
    $out += "# Settings below this line apply to all hosts again."
    $out += "Match all"
    $out += $ExportEnd
    return @{ Lines = $out; Count = $count; Names = $used }
}

function Test-ExportPresent {
    if (-not (Test-Path -LiteralPath $SshConfigFile)) { return $false }
    return (@(Get-Content -LiteralPath $SshConfigFile | Where-Object { $_.StartsWith($ExportStartPrefix) }).Count -gt 0)
}

# Keeps the last $BackupCount copies of .ssh\config before each write:
# config.bak.1 (newest) .. config.bak.10 (oldest), like Backup-Config.
function Backup-SshConfig {
    for ($i = $BackupCount - 1; $i -ge 1; $i--) {
        if (Test-Path -LiteralPath "$SshConfigFile.bak.$i") {
            Move-Item -LiteralPath "$SshConfigFile.bak.$i" -Destination "$SshConfigFile.bak.$($i + 1)" -Force
        }
    }
    Copy-Item -LiteralPath $SshConfigFile -Destination "$SshConfigFile.bak.1" -Force
}

# Writes the section: replaces an existing one in place, otherwise puts it at
# the top of the file. Returns the section info (count, names).
function Write-ExportSection {
    $section = Get-ExportSection
    $existing = @()
    if (Test-Path -LiteralPath $SshConfigFile) {
        $existing = @(Get-Content -LiteralPath $SshConfigFile)
        Backup-SshConfig
    } else {
        $dir = Split-Path -Path $SshConfigFile -Parent
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    }
    $start = -1
    $end = -1
    for ($i = 0; $i -lt $existing.Count; $i++) {
        if ($start -lt 0 -and $existing[$i].StartsWith($ExportStartPrefix)) { $start = $i }
        elseif ($start -ge 0 -and $existing[$i].Trim() -eq $ExportEnd) { $end = $i; break }
    }
    $out = @()
    if ($start -ge 0 -and $end -gt $start) {
        for ($i = 0; $i -lt $start; $i++) { $out += $existing[$i] }
        $out += $section.Lines
        for ($i = $end + 1; $i -lt $existing.Count; $i++) { $out += $existing[$i] }
    } elseif ($start -ge 0) {
        throw "found the start marker but not '$ExportEnd' in $SshConfigFile; fix the file by hand (the last backup is config.bak.1)"
    } else {
        $out += $section.Lines
        if ($existing.Count -gt 0) { $out += ""; $out += $existing }
    }
    Set-Content -LiteralPath $SshConfigFile -Value $out -Encoding Default -ErrorAction Stop
    return $section
}

# After any change from the menu: refresh the section if it has been exported
# before. Never stops the menu; a problem shows as the status line.
function Update-ExportIfPresent {
    try {
        if (Test-ExportPresent) { [void](Write-ExportSection) }
    } catch {
        Set-Status "⚠️ Couldn't refresh the export in $($SshConfigFile): $($_.Exception.Message)" Yellow
    }
}

# The "export" command.
function Invoke-Export {
    $first = -not (Test-ExportPresent)
    if ($first) {
        Write-Host "`n📤 Export your menu hosts to $SshConfigFile" -ForegroundColor Cyan
        Write-Host "   They're written as standard Host blocks in a marked section at the top of the file,"
        Write-Host "   so ssh <name>, scp, VS Code and sshm can use them. Anything else in the file stays as it is,"
        Write-Host "   and the file is backed up as config.bak.1 first (the last 10 are kept). After this, the section is refreshed"
        Write-Host "   automatically whenever you change entries in the menu."
        if (-not (Confirm-YesNo "Export now? (y/N)")) {
            Set-Status "Export cancelled." DarkGray
            return
        }
    }
    $s = Write-ExportSection
    Write-Host "`n✅ Exported $($s.Count) host(s) to $SshConfigFile. From any terminal:" -ForegroundColor Green
    foreach ($n in ($s.Names | Select-Object -First 20)) { Write-Host "   ssh $n" }
    if ($s.Names.Count -gt 20) { Write-Host "   ... and $($s.Names.Count - 20) more" }
    Write-Host "`nPress Enter to return to the menu..."
    [void](Read-Host)
    Set-Status "✅ Exported $($s.Count) host(s) to $SshConfigFile (backup: config.bak.1)." Green
}



# --- Load all SSH keys ---
function Get-LoadedKeys {
    try {
        return (& ssh-add -L 2>$null)
    } catch {
        return @()
    }
}

$LoadedKeys = Get-LoadedKeys

function Ensure-All-Keys-Added {
    param($keyList, $sshDir)
    foreach ($keyName in $keyList) {
        $keyPath = "$sshDir\$keyName"
        if (-not (Test-Path $keyPath)) {
            Write-Host "⚠️ Key not found: $keyPath" -ForegroundColor Yellow
            continue
        }
        $isLoaded = $false
        foreach ($line in $LoadedKeys) {
            if ($line -like "*$keyName*") { $isLoaded = $true; break }
        }
        if (-not $isLoaded) {
            Write-Host "`n🔐 Adding SSH key: $keyPath"
            & ssh-add "$keyPath"
            $LoadedKeys = Get-LoadedKeys
        }
    }
}

# --- Show loaded keys (skipped in the key window) ---
if (-not $KeyMode) {
    # --- Only add keys if requested ---
    if ($ShouldAddKeys) {
        Ensure-All-Keys-Added -keyList $privateKeys -sshDir $sshDir
    }

    Write-Host "`n✅ Currently loaded SSH keys (via ssh-agent):" -ForegroundColor Green
    try {
        $agentKeys = & ssh-add -L
        if ($agentKeys.Count -eq 0) {
            Write-Host "❌ No keys currently loaded in ssh-agent." -ForegroundColor Red
        } else {
            $agentKeys | ForEach-Object { Write-Host "  • $_" }
        }
    } catch {
        Write-Host "⚠️ Unable to retrieve keys from ssh-agent." -ForegroundColor Yellow
    }

    Start-Sleep -Seconds 3
}

# --- Build host menu items ---
function Build-MenuItems {
    param($hosts, $sshDir)
    $items = @()
    for ($h = 0; $h -lt $hosts.Count; $h++) {
        $parts = $hosts[$h].Text -split '#'
        if ($parts.Count -ge 4 -and $parts.Count -le 7) {
            # After Alias#Host#Username#Keyname, in any order: a start folder,
            # port=<n> and jump=<alias of another entry>. Anything wrong is
            # kept in Problem, shown on the menu line, and blocks connecting.
            $folder = ""
            $port = ""
            $jump = ""
            $problem = ""
            for ($f = 4; $f -lt $parts.Count; $f++) {
                $v = $parts[$f].Trim()
                if ($v -match '^(?i)port=(.*)$') {
                    if ($port) { $problem = "port= is given twice" }
                    $port = $Matches[1].Trim()
                    if ($port -notmatch '^\d{1,5}$' -or [int]$port -lt 1 -or [int]$port -gt 65535) { $problem = "port must be a number from 1 to 65535" }
                } elseif ($v -match '^(?i)jump=(.*)$') {
                    if ($jump) { $problem = "jump= is given twice" }
                    $jump = $Matches[1].Trim()
                    if (-not $jump) { $problem = "jump= has no alias" }
                } else {
                    if ($folder) { $problem = "more than one folder" }
                    $folder = $v
                }
            }
            $items += @{
                Alias    = $parts[0]
                Host     = $parts[1]
                Username = $parts[2]
                Keyname  = $parts[3]
                KeyPath  = "$sshDir\$($parts[3])"
                Folder   = $folder
                Port     = $port
                Jump     = $jump
                Problem  = $problem
                HostIdx  = $h
                # An alias starting with ----- makes this entry a separator line
                IsSeparator = ($parts[0] -match '^-----')
            }
        }
    }
    return $items
}

# --- Status line shown under the menu after an action ---
$StatusText = ""
$StatusColor = "Gray"
function Set-Status {
    param($text, $color = "Gray")
    $script:StatusText = $text
    $script:StatusColor = $color
}

function Confirm-YesNo {
    param($prompt)
    $answer = Read-Host "`n$prompt"
    return ($answer -match '^(y|yes)$')
}

# --- Entry editing: <n>e edit, <n>+ insert above, <n>- insert below ---
function Read-Field {
    param($label, $current, [switch]$AllowClear)
    while ($true) {
        $answer = Read-Host ("  {0,-8} [{1}]" -f $label, $current)
        if ($null -eq $answer) { $answer = "" }
        $answer = $answer.Trim()
        if ($answer -eq "") {
            if ($current -eq "" -and -not $AllowClear) {
                Write-Host "    ❌ $label is required." -ForegroundColor Red
                continue
            }
            return $current
        }
        if ($AllowClear -and $answer -eq "-") { return "" }
        if ($answer -match '#') {
            Write-Host "    ❌ '#' isn't allowed (it separates the fields). Try again." -ForegroundColor Red
            continue
        }
        if ($AllowClear -and $answer -match '\s') {
            Write-Host "    ❌ Folder can't contain spaces. Try again." -ForegroundColor Red
            continue
        }
        return $answer
    }
}

# An entry's line: folder, port (unless 22) and jump only when set, in that order.
function ConvertTo-EntryLine {
    param($alias, $hostName, $userName, $keyName, $folder, $port, $jump)
    $line = "$alias#$hostName#$userName#$keyName"
    if ($folder) { $line += "#$folder" }
    if ($port -and $port -ne "22") { $line += "#port=$port" }
    if ($jump) { $line += "#jump=$jump" }
    return $line
}

function Read-PortField {
    param($current)
    $shown = if ($current) { $current } else { "22" }
    while ($true) {
        $answer = (Read-Host ("  {0,-8} [{1}]" -f "Port", $shown)).Trim()
        if ($answer -eq "") { return "$current" }
        if ($answer -eq "-" -or $answer -eq "22") { return "" }
        if ($answer -match '^\d{1,5}$' -and [int]$answer -ge 1 -and [int]$answer -le 65535) { return $answer }
        Write-Host "    ❌ A number from 1 to 65535, or - for the default 22." -ForegroundColor Red
    }
}

# Jump via: the alias of another (non-separator) menu entry, or none.
function Read-JumpField {
    param($current, $selfAlias)
    $aliases = @(Build-MenuItems $hosts $sshDir | Where-Object { -not $_.IsSeparator -and $_.Alias -ne $selfAlias } | ForEach-Object { $_.Alias })
    $shown = if ($current) { $current } else { "none" }
    while ($true) {
        $answer = (Read-Host ("  {0,-8} [{1}]" -f "Jump via", $shown)).Trim()
        if ($answer -eq "") { return "$current" }
        if ($answer -eq "-" -or $answer -eq "none") { return "" }
        if ($answer -eq $selfAlias) {
            Write-Host "    ❌ An entry can't jump via itself." -ForegroundColor Red
            continue
        }
        $match = @($aliases | Where-Object { $_ -eq $answer })
        if ($match.Count -gt 0) { return $match[0] }
        Write-Host "    ❌ Not a menu alias. Choose one of: $($aliases -join ', ')  (or - for none)" -ForegroundColor Red
    }
}

# Asks for each field, starting from $start's values; returns the config line.
function Read-EntryFields {
    param($title, $start)
    Write-Host "`n$title  (press Enter to keep the value shown)" -ForegroundColor Cyan
    Write-Host "    For Folder, Port or Jump via, type - to remove it.`n"

    $alias    = Read-Field "Alias"    $start.Alias
    if ($alias -match '^-----') {
        # Separator line: the other fields aren't used, so fill them with "-"
        # to keep the line in the Alias#Host#Username#Keyname format.
        Write-Host "    Alias starts with ----- so this is a separator line; no other fields needed." -ForegroundColor DarkGray
        return "$alias#-#-#-"
    }
    $hostName = Read-Field "Host"     $start.Host
    $userName = Read-Field "Username" $start.Username
    $keyName  = Read-Field "Key"      $start.Keyname
    $folder   = Read-Field "Folder"   $start.Folder -AllowClear
    $port     = Read-PortField $start.Port
    $jump     = Read-JumpField $start.Jump $alias

    if (-not (Test-Path "$sshDir\$keyName")) {
        Write-Host "`n  ⚠️ Key file not found: $sshDir\$keyName" -ForegroundColor Yellow
    }

    return (ConvertTo-EntryLine $alias $hostName $userName $keyName $folder $port $jump)
}

function Edit-Entry {
    param($index, $entry)
    $oldLine = $hosts[$entry.HostIdx].Text
    $newLine = Read-EntryFields ("✏️  Editing entry [{0}]" -f $index) $entry

    if ($newLine -eq $oldLine) {
        Set-Status "No changes made to [$index]." DarkGray
        return
    }
    Write-Host "`n  Old: $oldLine"
    Write-Host "  New: $newLine" -ForegroundColor Green
    if (-not (Confirm-YesNo "Save? (y/N)")) {
        Set-Status "Edit of [$index] not saved." DarkGray
        return
    }
    $lines = @(Get-Content -LiteralPath $ConfigFile)
    $lines[$hosts[$entry.HostIdx].LineNo] = $newLine
    Write-Config $lines
    Set-Status "✅ Saved [$index]." Green
}

function Insert-Entry {
    param($index, $entry, [switch]$Below)
    # The new entry starts as a copy of the one it's inserted next to.
    if ($entry) {
        $start = $entry
        $where = if ($Below) { "below [$index]" } else { "above [$index]" }
    } else {
        $start = @{ Alias = ""; Host = ""; Username = ""; Keyname = ""; Folder = "" }
        $where = "as the first entry"
    }
    $newLine = Read-EntryFields "➕ New entry $where" $start

    Write-Host "`n  New: $newLine" -ForegroundColor Green
    if (-not (Confirm-YesNo "Insert? (y/N)")) {
        Set-Status "Nothing inserted." DarkGray
        return
    }

    $lines = @(Get-Content -LiteralPath $ConfigFile)
    if ($entry) {
        $at = $hosts[$entry.HostIdx].LineNo
        if ($Below) { $at++ }
    } else {
        $at = $lines.Count   # no hosts yet: add at the end of the file
    }
    $out = @()
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($i -eq $at) { $out += $newLine }
        $out += $lines[$i]
    }
    if ($at -ge $lines.Count) { $out += $newLine }
    Write-Config $out
    Set-Status "✅ Inserted $where." Green
}

function Remove-Entry {
    param($index, $entry)
    $line = $hosts[$entry.HostIdx].Text
    Write-Host "`n🗑️  Delete entry [$index]?" -ForegroundColor Yellow
    Write-Host "  $line"
    $answer = Read-Host "`nAre you sure? Type YES (in capitals) to delete"
    if ($answer -cne "YES") {
        Set-Status "Delete cancelled." DarkGray
        return
    }
    $skip = $hosts[$entry.HostIdx].LineNo
    $lines = @(Get-Content -LiteralPath $ConfigFile)
    $out = @()
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($i -ne $skip) { $out += $lines[$i] }
    }
    Write-Config $out
    Set-Status "✅ Deleted: $line" Green
}

# Moves host entry $from to position $to. Only host lines are reordered: key
# lines, comments and blank lines stay where they are in the file.
function Move-Entry {
    param($from, $to)
    $count = $hosts.Count
    if ($to -lt 0) { $to = 0 }
    if ($to -gt $count - 1) { $to = $count - 1 }
    if ($from -eq $to) {
        Set-Status "[$from] is already there." DarkGray
        return
    }

    $moving = $hosts[$from].Text
    $rest = @()
    for ($i = 0; $i -lt $count; $i++) {
        if ($i -ne $from) { $rest += $hosts[$i].Text }
    }
    $order = @()
    for ($i = 0; $i -lt $rest.Count; $i++) {
        if ($i -eq $to) { $order += $moving }
        $order += $rest[$i]
    }
    if ($to -ge $rest.Count) { $order += $moving }

    $lines = @(Get-Content -LiteralPath $ConfigFile)
    for ($k = 0; $k -lt $count; $k++) {
        $lines[$hosts[$k].LineNo] = $order[$k]
    }
    Write-Config $lines
    Set-Status "✅ Moved [$from] to [$to]." Green
}

# --- SSH key management ---
# ka = add a key pair (main menu and key window)
# kl = open the key window: `ssh.ps1 keys` in a new PowerShell window, where
#      <n>e edits a key's comment and <n>d deletes a key.

function Get-Today { return (Get-Date -Format "yyyy-MM-dd") }

# --- Key types the installed OpenSSH can generate ---
# `ssh -Q key-plain` lists them (e.g. ssh-ed25519, ecdsa-sha2-nistp384), without
# certificate variants. Older builds don't know key-plain, so fall back to
# `ssh -Q key`, and skip anything with -cert- either way: certificates can't
# be generated. ka builds its list from this, so new types such as ML-DSA
# (post-quantum, CNSA 2.0) appear when a Windows Update brings them.
function Get-PlainKeyTypes {
    try {
        $types = @(& ssh -Q key-plain 2>$null)
        if ($types.Count -eq 0) { $types = @(& ssh -Q key 2>$null) }
    } catch { return @() }
    return @($types | Where-Object { $_ -and $_ -notmatch '(?i)-cert-' })
}

# Post-quantum signature families, matched loosely by name because naming
# isn't settled yet: ML-DSA, SLH-DSA (SPHINCS+), Falcon (FN-DSA), XMSS.
$PQKeyPattern = '(?i)(ml-?dsa|slh-?dsa|sphincs|falcon|fn-?dsa|xmss)'

function Get-PQKeyTypes {
    return @(Get-PlainKeyTypes | Where-Object { $_ -match $PQKeyPattern })
}

# Label for a key type that isn't one of today's classical types (those are
# in ka's table). Not being in that table is what tells us it's newer than
# ecdsa-sha2-nistp384: ssh -Q's order isn't the order types were added.
# A name with both a post-quantum part and a classical part is a hybrid
# (e.g. mldsa44-ed25519): safe if either algorithm holds.
function Get-NewKeyTypeLabel {
    param($name)
    $pq = ""
    $level = ""
    if ($name -match '(?i)ml-?dsa-?(\d+)?') { $pq = "ML-DSA"; $level = $Matches[1] }
    elseif ($name -match '(?i)(slh-?dsa|sphincs)') { $pq = "SLH-DSA" }
    elseif ($name -match '(?i)(falcon|fn-?dsa)-?(\d+)?') { $pq = "Falcon/FN-DSA"; $level = $Matches[2] }
    elseif ($name -match '(?i)xmss') { $pq = "XMSS" }
    if (-not $pq) {
        return @{ Note = "New key type in your OpenSSH (newer than P-384)"; Warn = $false; WarnText = "" }
    }
    $alg = if ($level) { "$pq-$level" } else { $pq }
    if ($name -match '(?i)(ed25519|ed448|ecdsa|nistp\d+|rsa)') {
        return @{ Note = "Post-quantum hybrid: $alg + $($Matches[1]) (newer than P-384)"; Warn = $false; WarnText = "" }
    }
    if ($pq -eq "XMSS") {
        return @{ Note = "Post-quantum XMSS: stateful, see the warning"; Warn = $true
                  WarnText = "XMSS keys are stateful: every signature changes the key file, so restoring a backup or using a copy on two PCs can expose the key." }
    }
    if ($alg -eq "ML-DSA-87") {
        return @{ Note = "Recommended post 2026 (CNSA 2.0)"; Warn = $false; WarnText = "" }
    }
    return @{ Note = "Post-quantum $alg (newer than P-384)"; Warn = $false; WarnText = "" }
}

# Post-quantum hybrid key exchange (protects the session itself, whatever
# the key type), e.g. mlkem768x25519-sha256, sntrup761x25519-sha512.
function Get-PQKexAlgorithms {
    try { $kex = @(& ssh -Q kex 2>$null) } catch { return @() }
    return @($kex | Where-Object { $_ -match '(?i)(mlkem|sntrup|kyber)' })
}

# Show a one-off status the first time post-quantum key types are found; a
# marker file stops it repeating.
$MLDSANoticeFile = "$ConfigFile.mldsa-noticed"
function Show-MLDSANoticeOnce {
    try {
        if (Test-Path -LiteralPath $MLDSANoticeFile) { return }
        $found = @(Get-PQKeyTypes)
        if ($found.Count -eq 0) { return }
        $ver = "$(@(& ssh -V 2>&1) | Select-Object -First 1)"
        Set-Status "🆕 Your OpenSSH ($ver) now has post-quantum key types ($($found -join ', ')): ka offers them." Green
        Set-Content -LiteralPath $MLDSANoticeFile -Value "$(Get-Today) $($found -join ' ')"
    } catch { }
}

# Is this a key line in ssh-config-menu? (same rule as Read-Config)
function Test-KeyLine {
    param($line)
    $t = $line.Trim()
    return ($t -ne "" -and $t -notmatch '#' -and $t -notmatch '^\.ssh\s*=')
}

# One entry per key in $sshDir: found from *.pub files, plus private keys
# (files starting -----BEGIN ... PRIVATE KEY-----) that have no .pub.
function Get-KeyFiles {
    $files = @(Get-ChildItem -LiteralPath $sshDir -File -ErrorAction SilentlyContinue)
    $names = @()
    foreach ($f in $files) {
        if ($f.Name -like "*.pub") { $names += $f.Name.Substring(0, $f.Name.Length - 4) }
    }
    foreach ($f in $files) {
        if ($f.Name -like "*.pub" -or $names -contains $f.Name) { continue }
        $first = Get-Content -LiteralPath $f.FullName -TotalCount 1 -ErrorAction SilentlyContinue
        if ($first -match '^-----BEGIN .*PRIVATE KEY-----') { $names += $f.Name }
    }
    $names = @($names | Sort-Object)

    $agentList = @(& ssh-add -l 2>$null)
    $keys = @()
    foreach ($name in $names) {
        $priv = "$sshDir\$name"
        $pub = "$priv.pub"
        $key = @{
            Name = $name; Private = $priv; Public = $pub
            HasPrivate = (Test-Path -LiteralPath $priv); HasPublic = (Test-Path -LiteralPath $pub)
            Type = "?"; Bits = ""; Comment = ""; Fingerprint = ""; Loaded = $false
            InKeyList = ($privateKeys -contains $name); UsedBy = @()
        }
        if ($key.HasPublic) {
            # "256 SHA256:abc... the comment (ED25519)"
            $info = @(& ssh-keygen -l -f $pub 2>$null) | Select-Object -First 1
            if ($info -match '^(\d+)\s+(\S+)\s+(.*)\s+\(([^)]+)\)$') {
                $key.Bits = $Matches[1]; $key.Fingerprint = $Matches[2]
                $key.Comment = $Matches[3]; $key.Type = $Matches[4]
                if ($key.Comment -eq "no comment") { $key.Comment = "" }
            }
        }
        if ($key.Fingerprint) {
            $fp = $key.Fingerprint
            $key.Loaded = @($agentList | Where-Object { $_ -like "*$fp*" }).Count -gt 0
        }
        foreach ($h in $hosts) {
            $parts = $h.Text -split '#'
            if ($parts[3] -eq $name) { $key.UsedBy += $parts[0] }
        }
        $keys += $key
    }
    return $keys
}

# -a for ssh-keygen: rounds of key derivation (bcrypt) protecting a key's
# passphrase in the key file. Works for every key type; ssh-keygen's own
# default is 16. Higher is slower to brute-force a stolen key file, and
# slower to unlock (each ssh-add / connect with the passphrase).
$DefaultKdfRounds = 100

function Read-KdfRounds {
    Write-Host "    Passphrase protection rounds (-a). More rounds: harder to crack a stolen key file, slower to unlock. ssh-keygen's default is 16." -ForegroundColor DarkGray
    while ($true) {
        $answer = (Read-Host "  Rounds   [$DefaultKdfRounds]").Trim()
        if ($answer -eq "") { return "$DefaultKdfRounds" }
        if ($answer -match '^\d+$' -and [int]$answer -ge 1 -and [int]$answer -le 10000) {
            if ([int]$answer -gt 500) {
                Write-Host "    ⚠️ $answer rounds can make every unlock take several seconds or more." -ForegroundColor Yellow
            }
            return $answer
        }
        Write-Host "    ❌ A whole number from 1 to 10000 (or Enter for $DefaultKdfRounds)." -ForegroundColor Red
    }
}

function New-KeyPair {
    Write-Host "`n🔑 Create a new key pair  (press Enter to accept the value shown)" -ForegroundColor Cyan

    # The list is what this PC's OpenSSH can make (ssh -Q key-plain). Known
    # types get their usual ssh-keygen -t / -b and a note; any other type, e.g.
    # ML-DSA when it arrives, is passed to ssh-keygen -t by its full name
    # (ssh-keygen accepts the full names as well as short ones) with no -b,
    # like ed25519: post-quantum signature keys come in fixed sizes.
    $known = @{
        "ssh-ed25519"                        = @{ T = "ed25519";    B = "";     Len = "256 (fixed)";          File = "ed25519";    Note = "Common default" }
        "sk-ssh-ed25519@openssh.com"         = @{ T = "ed25519-sk"; B = "";     Len = "256 (fixed)";          File = "ed25519_sk"; Note = "needs a FIDO2 security key (e.g. YubiKey) plugged in" }
        "ecdsa-sha2-nistp256"                = @{ T = "ecdsa";      B = "256";  Len = "256 (P-256)";          File = "ecdsa256";   Note = "" }
        "ecdsa-sha2-nistp384"                = @{ T = "ecdsa";      B = "384";  Len = "384 (P-384)";          File = "ecdsa384";   Note = "Recommended 2026 ECDSA P-384 (CNSA 1.0)" }
        "ecdsa-sha2-nistp521"                = @{ T = "ecdsa";      B = "521";  Len = "521 (P-521)";          File = "ecdsa521";   Note = "" }
        "sk-ecdsa-sha2-nistp256@openssh.com" = @{ T = "ecdsa-sk";   B = "";     Len = "256 (fixed)";          File = "ecdsa_sk";   Note = "needs a FIDO2 security key (e.g. YubiKey) plugged in" }
        "ssh-dss"                            = @{ T = "dsa";        B = "1024"; Len = "1024 (fixed for DSA)"; File = "dsa";        Note = "Deprecated: insecure, refused by current servers"; Warn = $true }
        "ssh-rsa"                            = @{ T = "rsa";        B = "";     Len = "";                     File = "rsa";        Note = "RSA: widely supported; use 3072 or 4096 bits" }
    }
    $types = @(Get-PlainKeyTypes)
    if ($types.Count -eq 0) { $types = @("ssh-ed25519", "ecdsa-sha2-nistp384", "ssh-rsa") }   # couldn't ask ssh

    $opts = @()
    foreach ($t in $types) {
        $k = $known[$t]
        if ($k) {
            $opts += @{ Name = $t; T = $k.T; B = $k.B; Len = $k.Len; File = $k.File; Note = $k.Note; Warn = [bool]$k.Warn
                        WarnText = "$t keys are insecure and refused by current OpenSSH servers." }
        } else {
            $label = Get-NewKeyTypeLabel $t
            $file = (($t -replace '^(?i)ssh-', '') -replace '@.*$', '') -replace '[^A-Za-z0-9._-]', ''
            $opts += @{ Name = $t; T = $t; B = ""; Len = "set by the type"; File = $file; Note = $label.Note; Warn = $label.Warn; WarnText = $label.WarnText }
        }
    }
    $opts += @{ Name = "other"; T = ""; B = ""; Len = ""; File = ""; Note = "type an ssh-keygen -t value yourself"; Warn = $false }

    # Default: P-384 if offered, else ed25519, else the first.
    $def = 1
    for ($i = $opts.Count - 1; $i -ge 0; $i--) { if ($opts[$i].Name -eq "ssh-ed25519") { $def = $i + 1 } }
    for ($i = 0; $i -lt $opts.Count; $i++) { if ($opts[$i].Name -eq "ecdsa-sha2-nistp384") { $def = $i + 1 } }

    Write-Host "  Types:"
    for ($i = 0; $i -lt $opts.Count; $i++) {
        $line = "    [$($i + 1)] $($opts[$i].Name)"
        if ($opts[$i].Note) { $line += ": $($opts[$i].Note)" }
        if ($opts[$i].Warn) { Write-Host $line -ForegroundColor DarkGray } else { Write-Host $line }
    }
    if (@($types | Where-Object { $_ -match $PQKeyPattern }).Count -eq 0) {
        Write-Host "    (your OpenSSH has no post-quantum key types yet)" -ForegroundColor DarkGray
    }

    while ($true) {
        $answer = (Read-Host "  Type     [$def]").Trim()
        if ($answer -eq "") { $answer = "$def" }
        $pick = $null
        if ($answer -match '^\d+$' -and [int]$answer -ge 1 -and [int]$answer -le $opts.Count) {
            $pick = $opts[[int]$answer - 1]
        } else {
            # Also accept a listed name, or a few short forms.
            $want = $answer
            if ($answer -match '^(?i)(p-?384|ecdsa-?384)$') { $want = "ecdsa-sha2-nistp384" }
            elseif ($answer -eq "ed25519") { $want = "ssh-ed25519" }
            elseif ($answer -eq "rsa") { $want = "ssh-rsa" }
            foreach ($o in $opts) { if ($o.Name -eq $want) { $pick = $o } }
        }
        if (-not $pick) {
            Write-Host "    ❌ Enter 1 to $($opts.Count)." -ForegroundColor Red
            continue
        }
        if ($pick.Warn -and -not (Confirm-YesNo "$($pick.WarnText) Create one anyway? (y/N)")) {
            continue
        }
        $opt = $pick
        break
    }
    $type = $opt.T
    $bits = $opt.B

    if ($opt.Name -eq "other") {
        # For a key type this menu can't list: the -t value is passed to
        # ssh-keygen as typed, so its own error shows if it's wrong.
        Write-Host "    Type the -t value for ssh-keygen. 'ssh -Q key-plain' lists the types your OpenSSH supports." -ForegroundColor DarkGray
        while ($true) {
            $type = (Read-Host "  -t value").Trim()
            if ($type -match '^[A-Za-z0-9@._-]+$') { break }
            Write-Host "    ❌ Letters, numbers, @ . _ and - only." -ForegroundColor Red
        }
        while ($true) {
            $answer = (Read-Host "  Length   [none]").Trim()
            if ($answer -eq "") { break }
            if ($answer -match '^\d+$') { $bits = $answer; break }
            Write-Host "    ❌ A number, or Enter for none." -ForegroundColor Red
        }
        $fileTag = (($type -replace '^(?i)ssh-', '') -replace '@.*$', '') -replace '[^A-Za-z0-9._-]', ''
    } elseif ($opt.Name -eq "ssh-rsa") {
        $allowed = @("2048", "3072", "4096")
        while ($true) {
            $answer = (Read-Host "  Length   [4096]  (2048 / 3072 / 4096)").Trim()
            if ($answer -eq "") { $bits = "4096"; break }
            if ($allowed -contains $answer) { $bits = $answer; break }
            Write-Host "    ❌ Choose one of: $($allowed -join ', ')" -ForegroundColor Red
        }
        $fileTag = "rsa$bits"
    } else {
        Write-Host "  Length   $($opt.Len)"
        $fileTag = $opt.File
    }

    $today = Get-Today
    # e.g. id_ecdsa384_2026-12-06, id_ed25519_2026-12-06, id_rsa4096_2026-12-06
    $defaultName = "id_$($fileTag)_$today"
    # If that name is taken (e.g. a second key the same day), suggest the next
    # free one: ..._b, ..._c, ...
    $base = $defaultName
    foreach ($letter in "bcdefghijklmnopqrstuvwxyz".ToCharArray()) {
        if (-not (Test-Path -LiteralPath "$sshDir\$defaultName") -and -not (Test-Path -LiteralPath "$sshDir\$defaultName.pub")) { break }
        $defaultName = "$($base)_$letter"
    }
    while ($true) {
        $name = (Read-Host "  Name     [$defaultName]").Trim()
        if ($name -eq "") { $name = $defaultName }
        if ($name -notmatch '^[A-Za-z0-9._-]+$') {
            Write-Host "    ❌ Use letters, numbers, . _ and - only." -ForegroundColor Red
            continue
        }
        if ((Test-Path -LiteralPath "$sshDir\$name") -or (Test-Path -LiteralPath "$sshDir\$name.pub")) {
            Write-Host "    ❌ $name already exists in $sshDir. Choose another name." -ForegroundColor Red
            continue
        }
        break
    }

    $defaultComment = "$env:USERNAME@$env:COMPUTERNAME $today"
    $comment = (Read-Host "  Comment  [$defaultComment]").Trim()
    if ($comment -eq "") { $comment = $defaultComment }
    $rounds = Read-KdfRounds

    $path = "$sshDir\$name"
    $kgArgs = @("-t", $type)
    if ($bits) { $kgArgs += @("-b", $bits) }
    $kgArgs += @("-a", $rounds, "-f", $path, "-C", $comment)

    $shown = ($kgArgs | ForEach-Object { if ($_ -match '\s') { "`"$_`"" } else { $_ } }) -join ' '
    Write-Host "`n  Running: ssh-keygen $shown" -ForegroundColor DarkGray
    Write-Host "  ssh-keygen will now ask for a passphrase (Enter twice for none).`n"
    & ssh-keygen @kgArgs

    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $path)) {
        # Pause so ssh-keygen's own message stays readable; the menu redraw
        # would otherwise clear it.
        Write-Host "`nPress Enter to continue..."
        [void](Read-Host)
        Set-Status "❌ ssh-keygen didn't create $name (see its message above). For a key type ka got wrong, use 'other' and type the -t value." Red
        return
    }
    Write-Host "`n✅ Created $name and $name.pub" -ForegroundColor Green

    # Add to the key list in ssh-config-menu, after the last key line
    # (or after the .ssh line, or at the top), so `ssh.ps1 add` loads it.
    $lines = @(Get-Content -LiteralPath $ConfigFile)
    $at = 0
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i].Trim() -match '^\.ssh\s*=' -and $at -eq 0) { $at = $i + 1 }
        if (Test-KeyLine $lines[$i]) { $at = $i + 1 }
    }
    $out = @()
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($i -eq $at) { $out += $name }
        $out += $lines[$i]
    }
    if ($at -ge $lines.Count) { $out += $name }
    Write-Config $out
    Write-Host "   Added $name to the key list in ssh-config-menu"

    $pubText = (Get-Content -LiteralPath "$path.pub" -TotalCount 1)
    Write-Host "`n   Public key (paste into the server's ~/.ssh/authorized_keys):"
    Write-Host "   $pubText" -ForegroundColor Cyan
    try {
        Set-Clipboard -Value $pubText -ErrorAction Stop
        Write-Host "   📋 Copied to clipboard."
    } catch {
        Write-Host "   (Couldn't copy to the clipboard; copy it from above.)" -ForegroundColor Yellow
    }

    if (Confirm-YesNo "Load it into ssh-agent now? (y/N)") {
        & ssh-add $path
    }
    if (Confirm-YesNo "Install it on one of your menu hosts now? (y/N)") {
        $newKey = @{ Name = $name; Private = $path; Public = "$path.pub"; HasPrivate = $true; HasPublic = $true }
        Install-KeyOnChosenHost $newKey
        return
    }
    Write-Host "`nPress Enter to continue..."
    [void](Read-Host)
    Set-Status "✅ Created $name." Green
}

function Edit-KeyComment {
    param($index, $key)
    if (-not $key.HasPrivate) {
        Set-Status "❌ $($key.Name): the private key isn't in $sshDir, so its comment can't be changed." Red
        return
    }
    Write-Host "`n✏️  Edit comment of key [$index] $($key.Name)  (press Enter to keep it)" -ForegroundColor Cyan
    $new = (Read-Host "  Comment  [$($key.Comment)]").Trim()
    if ($new -eq "" -or $new -eq $key.Comment) {
        Set-Status "No change to [$index]." DarkGray
        return
    }
    Write-Host "`n  ssh-keygen may ask for the key's passphrase.`n" -ForegroundColor DarkGray
    & ssh-keygen -c -C $new -f $key.Private
    if ($LASTEXITCODE -ne 0) {
        Write-Host "`nPress Enter to continue..."
        [void](Read-Host)
        Set-Status "❌ ssh-keygen couldn't change the comment of $($key.Name) (see its message above)." Red
        return
    }
    $note = ""
    if ($key.Loaded) { $note = " ssh-agent shows the old comment until the key is loaded again." }
    Set-Status "✅ Comment of $($key.Name) is now: $new.$note" Green
}

function Set-KeyPassphrase {
    param($index, $key)
    if (-not $key.HasPrivate) {
        Set-Status "❌ $($key.Name): the private key isn't in $sshDir, so its passphrase can't be changed." Red
        return
    }
    Write-Host "`n🔐 Change passphrase of key [$index] $($key.Name)" -ForegroundColor Cyan
    Write-Host "   ssh-keygen will ask for the current passphrase (just Enter if it has none),"
    Write-Host "   then the new one twice. Enter twice for no passphrase, but then anyone who"
    Write-Host "   gets a copy of the file can use the key."
    Write-Host "   Older-format keys (BEGIN RSA PRIVATE KEY) are saved in the newer OpenSSH"
    Write-Host "   format; they work the same with ssh." -ForegroundColor DarkGray
    $rounds = Read-KdfRounds
    if (-not (Confirm-YesNo "Continue? (y/N)")) {
        Set-Status "Passphrase change cancelled." DarkGray
        return
    }
    Write-Host ""
    # ssh-keygen reads the passphrases itself, so they never pass through PowerShell.
    # -a sets the passphrase protection rounds for the re-saved key file
    & ssh-keygen -p -a $rounds -f $key.Private
    if ($LASTEXITCODE -ne 0) {
        Write-Host "`nPress Enter to continue..."
        [void](Read-Host)
        Set-Status "❌ Passphrase of $($key.Name) not changed (see ssh-keygen's message above). The key file is unchanged." Red
        return
    }
    $note = ""
    if ($key.Loaded) { $note = " ssh-agent keeps using the loaded copy; the next .\ssh.ps1 add asks for the new passphrase." }
    Set-Status "✅ Passphrase of $($key.Name) changed.$note" Green
}

function Remove-Key {
    param($index, $key)
    Write-Host "`n🗑️  Delete key [$index] $($key.Name)?" -ForegroundColor Yellow
    if ($key.HasPrivate) { Write-Host "  $($key.Private)" }
    if ($key.HasPublic)  { Write-Host "  $($key.Public)" }
    if ($key.UsedBy.Count -gt 0) {
        Write-Host "`n  ⚠️ Used by menu entries: $($key.UsedBy -join ', ')" -ForegroundColor Yellow
        Write-Host "     They won't be able to connect with this key any more." -ForegroundColor Yellow
    }
    if ($key.InKeyList) { Write-Host "  It will also be removed from the key list in ssh-config-menu." }

    $answer = Read-Host "`nAre you sure? Type YES (in capitals) to delete"
    if ($answer -cne "YES") {
        Set-Status "Delete cancelled." DarkGray
        return
    }

    if ($key.Loaded -and $key.HasPrivate) { & ssh-add -d $key.Private 2>&1 | Out-Null }

    # Moved, not erased: a deleted private key can't be recovered otherwise.
    $bin = "$sshDir\deleted\$(Get-Date -Format 'yyyy-MM-dd_HHmmss')"
    New-Item -ItemType Directory -Path $bin -Force | Out-Null
    if ($key.HasPrivate) { Move-Item -LiteralPath $key.Private -Destination $bin -Force }
    if ($key.HasPublic)  { Move-Item -LiteralPath $key.Public  -Destination $bin -Force }

    if ($key.InKeyList) {
        $lines = @(Get-Content -LiteralPath $ConfigFile)
        $out = @()
        foreach ($l in $lines) {
            if (-not ((Test-KeyLine $l) -and $l.Trim() -eq $key.Name)) { $out += $l }
        }
        Write-Config $out
    }
    Set-Status "✅ Deleted $($key.Name) (moved to $bin)." Green
}

# --- Install a public key on a host ---
# Main menu <n>i (pick a key), key window <n>i (pick a host), or after ka.

function Select-FromList {
    param($title, $labels)
    Write-Host "`n$title" -ForegroundColor Cyan
    for ($i = 0; $i -lt $labels.Count; $i++) { Write-Host ("  [{0}] {1}" -f $i, $labels[$i]) }
    while ($true) {
        $answer = (Read-Host "`nNumber (Enter to cancel)").Trim()
        if ($answer -eq "") { return -1 }
        if ($answer -match '^\d+$' -and [int]$answer -lt $labels.Count) { return [int]$answer }
        Write-Host "    ❌ Enter 0 to $($labels.Count - 1)." -ForegroundColor Red
    }
}

function Get-HostLabel {
    param($e)
    return ("{0}@{1} ({2}) [key: {3}]" -f $e.Username, $e.Host, $e.Alias, $e.Keyname)
}

# Run on the server, with the public key line on stdin: strip Windows CRs,
# make sure authorized_keys ends with a newline, then append the key only if
# that exact line isn't already there. Then fix SELinux labels if the server
# uses SELinux (as ssh-copy-id does). No double quotes, so it survives
# Windows PowerShell's argument passing to ssh.exe.
$InstallKeyCommand = 'umask 077; mkdir -p ~/.ssh && tr -d ''\r'' > ~/.ssh/.ssh-ps1-newkey && touch ~/.ssh/authorized_keys && ' +
    'if [ -s ~/.ssh/authorized_keys ] && [ $(tail -c1 ~/.ssh/authorized_keys | wc -l) -eq 0 ]; then echo >> ~/.ssh/authorized_keys; fi; ' +
    'if grep -qxFf ~/.ssh/.ssh-ps1-newkey ~/.ssh/authorized_keys; then echo SSHPS1-ALREADY; ' +
    'else cat ~/.ssh/.ssh-ps1-newkey >> ~/.ssh/authorized_keys && echo SSHPS1-ADDED; fi; rm -f ~/.ssh/.ssh-ps1-newkey; ' +
    'if command -v restorecon >/dev/null 2>&1; then restorecon -F ~/.ssh ~/.ssh/authorized_keys >/dev/null 2>&1; fi'

function Install-PublicKey {
    param($key, $entry, $entryIndex)
    if (-not $key.HasPublic) {
        Set-Status "❌ $($key.Name).pub not found in $sshDir, so there's nothing to install." Red
        return
    }
    $target = "$($entry.Username)@$($entry.Host)"
    Write-Host "`n📤 Install $($key.Name).pub on $target" -ForegroundColor Cyan
    Write-Host "   Signs in the way entry [$entryIndex] does (key $($entry.Keyname)); if that key isn't"
    Write-Host "   accepted, ssh tries your ssh-agent keys and then asks for the password."
    Write-Host "   The key is added to ~/.ssh/authorized_keys on $target unless it's already there."
    if (-not (Confirm-YesNo "Go ahead? (y/N)")) {
        Set-Status "Install cancelled." DarkGray
        return
    }

    $pubLine = Get-Content -LiteralPath $key.Public -TotalCount 1
    Write-Host ""
    $extra = @(Get-SshExtraArgs $entry)
    $output = @($pubLine | & ssh -i $entry.KeyPath @extra $target $InstallKeyCommand)

    if ($output -contains "SSHPS1-ADDED") {
        Write-Host "✅ Added $($key.Name) to ~/.ssh/authorized_keys on $target" -ForegroundColor Green
    } elseif ($output -contains "SSHPS1-ALREADY") {
        Write-Host "✅ $($key.Name) was already in ~/.ssh/authorized_keys on $target" -ForegroundColor Green
    } else {
        $output | ForEach-Object { Write-Host "   $_" }
        Write-Host "`nPress Enter to continue..."
        [void](Read-Host)
        Set-Status "❌ Couldn't install $($key.Name) on $target (ssh exit code $LASTEXITCODE)." Red
        return
    }

    # Prove the new key works on its own before offering to switch to it.
    Write-Host "`n🔎 Testing sign-in with $($key.Name) only (it may ask for its passphrase)..."
    $test = @(& ssh -i $key.Private -o IdentitiesOnly=yes -o PreferredAuthentications=publickey @extra $target echo SSHPS1-OK)
    if (-not ($test -contains "SSHPS1-OK")) {
        Write-Host "`nPress Enter to continue..."
        [void](Read-Host)
        Set-Status "⚠️ Installed $($key.Name) on $target, but signing in with it failed. Entry [$entryIndex] left unchanged." Yellow
        return
    }
    Write-Host "✅ Signed in with $($key.Name)." -ForegroundColor Green

    if ($entry.Keyname -ne $key.Name) {
        if (Confirm-YesNo "Switch menu entry [$entryIndex] ($($entry.Alias)) to use $($key.Name)? (y/N)") {
            $parts = $hosts[$entry.HostIdx].Text -split '#'
            $parts[3] = $key.Name
            $lines = @(Get-Content -LiteralPath $ConfigFile)
            $lines[$hosts[$entry.HostIdx].LineNo] = $parts -join '#'
            Write-Config $lines
            Set-Status "✅ Installed $($key.Name) on $target and switched entry [$entryIndex] to it." Green
            return
        }
    }
    Set-Status "✅ Installed $($key.Name) on $target and tested it." Green
}

# Pick a host from the menu entries, then install $key there.
function Install-KeyOnChosenHost {
    param($key)
    $entries = @(Build-MenuItems $hosts $sshDir)
    if ($entries.Count -eq 0) {
        Set-Status "❌ There are no menu entries to install on." Red
        return
    }
    # Separator lines aren't hosts: leave them out, remembering each host's
    # menu number for the messages.
    $labels = @()
    $choices = @()
    $menuNumbers = @()
    for ($n = 0; $n -lt $entries.Count; $n++) {
        if ($entries[$n].IsSeparator) { continue }
        $labels += (Get-HostLabel $entries[$n])
        $choices += $entries[$n]
        $menuNumbers += $n
    }
    $pick = Select-FromList "📤 Install $($key.Name).pub on which host?" $labels
    if ($pick -lt 0) {
        Set-Status "Install cancelled." DarkGray
        return
    }
    Install-PublicKey $key $choices[$pick] $menuNumbers[$pick]
}

# Pick a key from the .ssh folder, then install it on menu entry $index.
function Install-ChosenKeyOnHost {
    param($index, $entry)
    $keys = @(Get-KeyFiles | Where-Object { $_.HasPublic })
    if ($keys.Count -eq 0) {
        Set-Status "❌ No public keys (*.pub) found in $sshDir. ka creates one." Red
        return
    }
    $labels = @()
    foreach ($k in $keys) { $labels += ("{0}  {1} {2}  {3}" -f $k.Name, $k.Type, $k.Bits, $k.Comment) }
    $pick = Select-FromList ("📤 Install which key on [{0}] {1}?" -f $index, (Get-HostLabel $entry)) $labels
    if ($pick -lt 0) {
        Set-Status "Install cancelled." DarkGray
        return
    }
    Install-PublicKey $keys[$pick] $entry $index
}

# --- Key watch (kw): snapshot what OpenSSH offers and has released, and
# show what changed since the last saved snapshot ---
# Runs only when asked, as it goes to the network. It checks your installed
# OpenSSH (ssh -V, key types, post-quantum key exchange), Microsoft's latest
# Win32-OpenSSH release on GitHub, and OpenSSH's release notes. The baseline
# is saved in ssh-config-menu.watch as Field=value lines.
$WatchFile = "$ConfigFile.watch"
$WatchFields = @("Installed", "KeyTypes", "PQKex", "MSRelease", "MSPublished", "OpenSSHLatest", "OpenSSHNotesPQ")
$WatchLabels = @{
    Installed       = "Installed OpenSSH"
    KeyTypes        = "Your key types"
    PQKex           = "PQ key exchange"
    MSRelease       = "Microsoft release"
    MSPublished     = "  published"
    OpenSSHLatest   = "OpenSSH (upstream)"
    OpenSSHNotesPQ  = "Notes mention PQ keys"
}

function Read-WatchSnapshot {
    if (-not (Test-Path -LiteralPath $WatchFile)) { return $null }
    $snap = @{}
    foreach ($l in @(Get-Content -LiteralPath $WatchFile)) {
        $i = $l.IndexOf('=')
        if ($i -gt 0) { $snap[$l.Substring(0, $i)] = $l.Substring($i + 1) }
    }
    return $snap
}

function Save-WatchSnapshot {
    param($old, $now)
    $lines = @("Checked=$(Get-Date -Format 'yyyy-MM-dd HH:mm')")
    foreach ($f in $WatchFields) {
        # A value that couldn't be checked this time keeps its previous one.
        $v = $now[$f]
        if ($null -eq $v -and $old) { $v = $old[$f] }
        if ($null -ne $v) { $lines += "$f=$v" }
    }
    Set-Content -LiteralPath $WatchFile -Value $lines
}

# "OpenSSH_for_Windows_9.5p1" or "v9.8.3.0p2-Preview" -> 905 / 908, for comparing.
function Get-MajorMinor {
    param($text)
    if ("$text" -match '(\d+)\.(\d+)') { return ([int]$Matches[1] * 100 + [int]$Matches[2]) }
    return -1
}

# Where the release notes first mention post-quantum signature keys, e.g.
#   yes (OpenSSH 10.6: "…added experimental ML-DSA keys…")
# The notes list releases newest first, each under a heading like
# "OpenSSH 10.6/10.6p1 (2026-04-02)"; the heading above the first mention
# says which release it's in. Line by line, cmdlets and string methods only.
function Get-NotesPQMention {
    param($notes)
    $release = ""
    foreach ($line in ($notes -split "`n")) {
        $text = (($line -replace '<[^>]+>', ' ') -replace '&nbsp;', ' ') -replace '\s+', ' '
        $text = $text.Trim()
        if ($text -match 'OpenSSH (\d+\.\d+(p\d+)?)(/\S+)?\s*\(\d{4}-\d{2}-\d{2}\)') { $release = $Matches[1] }
        if ($text -match '(?i)(ml-?dsa|slh-?dsa)') {
            # From about 40 characters before the match to the end of its
            # sentence (the next ". "), at most 200 characters after it.
            # No [Math]:: calls, which Constrained Language Mode may block.
            $at = $text.IndexOf($Matches[0])
            $from = $at - 40
            if ($from -lt 0) { $from = 0 }
            $limit = $at + $Matches[0].Length + 200
            if ($limit -gt $text.Length) { $limit = $text.Length }
            $to = $limit
            $dot = $text.IndexOf(". ", $at)
            if ($dot -ge 0 -and $dot + 1 -lt $limit) { $to = $dot + 1 }
            elseif ($text.EndsWith(".") -and $limit -eq $text.Length) { $to = $text.Length }
            $snippet = $text.Substring($from, $to - $from)
            if ($from -gt 0) { $snippet = "…" + $snippet }
            if ($to -lt $text.Length) { $snippet += "…" }
            $where = if ($release) { "OpenSSH $($release): " } else { "" }
            return "yes ($where`"$snippet`")"
        }
    }
    return "no"
}

function Get-WatchCurrent {
    $now = @{}
    $errors = @()
    try { $now.Installed = "$(@(& ssh -V 2>&1) | Select-Object -First 1)" } catch { $now.Installed = $null }
    $now.KeyTypes = (@(Get-PlainKeyTypes) -join ' ')
    $kex = @(Get-PQKexAlgorithms)
    $now.PQKex = if ($kex.Count -gt 0) { $kex -join ' ' } else { "none" }

    # Microsoft's latest Win32-OpenSSH release (GitHub's public API, no account needed).
    $now.MSRelease = $null
    $now.MSPublished = $null
    try {
        $rel = Invoke-RestMethod -UseBasicParsing -TimeoutSec 20 -ErrorAction Stop `
            -Uri "https://api.github.com/repos/PowerShell/Win32-OpenSSH/releases/latest"
        $now.MSRelease = "$($rel.tag_name)"
        if ($rel.published_at -is [datetime]) { $now.MSPublished = $rel.published_at.ToString('yyyy-MM-dd') }
        elseif ("$($rel.published_at)" -match '^\d{4}-\d{2}-\d{2}') { $now.MSPublished = $Matches[0] }
    } catch {
        $errors += "api.github.com ($($_.Exception.Message))"
    }

    # OpenSSH's own release notes: newest version, and whether post-quantum
    # signature keys (ML-DSA, SLH-DSA) are mentioned yet.
    $now.OpenSSHLatest = $null
    $now.OpenSSHNotesPQ = $null
    try {
        $notes = (Invoke-WebRequest -UseBasicParsing -TimeoutSec 20 -ErrorAction Stop `
            -Uri "https://www.openssh.com/releasenotes.html").Content
        if ($notes -match 'OpenSSH (\d+\.\d+(p\d+)?)') { $now.OpenSSHLatest = $Matches[1] }
        $now.OpenSSHNotesPQ = Get-NotesPQMention $notes
    } catch {
        $errors += "www.openssh.com ($($_.Exception.Message))"
    }
    return @{ Values = $now; Errors = $errors }
}

function Show-KeyWatch {
    Write-Host "`n🔭 Key watch: checking your OpenSSH and what has been released..." -ForegroundColor Cyan
    $old = Read-WatchSnapshot
    $cur = Get-WatchCurrent
    $now = $cur.Values

    if ($old) { Write-Host "   Compared with the baseline saved $($old.Checked)`n" }
    else { Write-Host "   No baseline yet: save this check and later runs show what changed.`n" }

    $changes = 0
    foreach ($f in $WatchFields) {
        $label = "{0,-22}" -f $WatchLabels[$f]
        $new = $now[$f]
        $prev = if ($old) { $old[$f] } else { $null }
        if ($null -eq $new) {
            $was = if ($prev) { " (last: $prev)" } else { "" }
            Write-Host "   $label couldn't check$was" -ForegroundColor Yellow
            continue
        }
        if ($f -eq "KeyTypes") {
            # Show which types came or went rather than the whole list.
            $newList = @("$new" -split ' ' | Where-Object { $_ })
            $text = "$($newList.Count) types"
            if ($null -ne $prev -and $prev -ne $new) {
                $prevList = @("$prev" -split ' ' | Where-Object { $_ })
                $added = @($newList | Where-Object { $prevList -notcontains $_ })
                $removed = @($prevList | Where-Object { $newList -notcontains $_ })
                $changes++
                Write-Host "   $label $text   🆕" -ForegroundColor Green
                foreach ($a in $added) { Write-Host "      + $a" -ForegroundColor Green }
                foreach ($r in $removed) { Write-Host "      - $r" -ForegroundColor Yellow }
            } else {
                $pq = @($newList | Where-Object { $_ -match $PQKeyPattern })
                $suffix = if ($pq.Count -gt 0) { " (post-quantum: $($pq -join ', '))" } else { " (no post-quantum signature keys yet)" }
                $text += $suffix
                Write-Host "   $label $text"
            }
            continue
        }
        if ($null -ne $prev -and $prev -ne $new) {
            $changes++
            Write-Host "   $label $prev → $new   🆕" -ForegroundColor Green
        } else {
            Write-Host "   $label $new"
        }
    }

    # Is Microsoft (or OpenSSH) ahead of what's installed?
    $inst = Get-MajorMinor $now.Installed
    $ms = Get-MajorMinor $now.MSRelease
    $up = Get-MajorMinor $now.OpenSSHLatest
    if ($inst -gt 0 -and $ms -gt $inst) {
        Write-Host "`n   Microsoft has released a newer OpenSSH than yours; Windows Update usually delivers it later." -ForegroundColor DarkGray
    }
    if ($inst -gt 0 -and $up -gt $inst) {
        Write-Host "   OpenSSH itself is further ahead again; new features reach Microsoft's build after that." -ForegroundColor DarkGray
    }
    foreach ($e in $cur.Errors) {
        Write-Host "   ⚠️ Couldn't reach $e" -ForegroundColor Yellow
    }

    $prompt = if ($old) { "Save this as the new baseline? (y/N)" } else { "Save this as your baseline? (y/N)" }
    if (Confirm-YesNo $prompt) {
        Save-WatchSnapshot $old $now
        $saved = " Baseline saved."
    } else {
        $saved = ""
    }
    if (-not $old) { Set-Status "🔭 Key watch: first check done.$saved" Cyan }
    elseif ($changes -gt 0) { Set-Status "🔭 Key watch: $changes change(s) since $($old.Checked).$saved" Green }
    else { Set-Status "🔭 Key watch: nothing changed since $($old.Checked).$saved" DarkGray }
}

# The key window (`ssh.ps1 keys`, opened by kl)
function Show-KeyManager {
    Show-MLDSANoticeOnce
    while ($true) {
        Clear-Host
        Read-Config
        $keys = @(Get-KeyFiles)

        Write-Host "`n🔑 SSH keys in $sshDir" -ForegroundColor Cyan
        $pqKex = @(Get-PQKexAlgorithms)
        if ($pqKex.Count -gt 0) {
            Write-Host "   Post-quantum key exchange: available ($($pqKex -join ', '))" -ForegroundColor DarkGray
        } else {
            Write-Host "   Post-quantum key exchange: not in your OpenSSH" -ForegroundColor DarkGray
        }
        if ($keys.Count -eq 0) { Write-Host "  (no keys found; ka creates one)" -ForegroundColor Yellow }
        for ($i = 0; $i -lt $keys.Count; $i++) {
            $k = $keys[$i]
            $size = if ($k.Bits) { "$($k.Type) $($k.Bits)" } else { $k.Type }
            Write-Host ("[{0}] {1}  {2}  {3}" -f $i, $k.Name, $size, $k.Comment)
            $flags = @()
            if ($k.Loaded) { $flags += "loaded in ssh-agent" }
            if ($k.InKeyList) { $flags += "in key list" }
            if ($k.UsedBy.Count -gt 0) { $flags += "used by: $($k.UsedBy -join ', ')" }
            if (-not $k.HasPrivate) { $flags += "no private key file" }
            if (-not $k.HasPublic) { $flags += "no .pub file" }
            if ($flags.Count -gt 0) { Write-Host ("      {0}" -f ($flags -join ' · ')) -ForegroundColor DarkGray }
        }
        Write-Host "`nAfter a number:  e edit comment   p passphrase   d delete   i install on a host" -ForegroundColor DarkGray
        Write-Host "On its own:       ka add key   kw key watch   x close" -ForegroundColor DarkGray
        if ($StatusText) {
            Write-Host "`n$StatusText" -ForegroundColor $StatusColor
            Set-Status ""
        }

        $choiceRaw = (Read-Host "`nEnter your choice").Trim()
        try {
            if ($choiceRaw -match '^x$') { return }
            elseif ($choiceRaw -match '^ka$') { New-KeyPair }
            elseif ($choiceRaw -match '^kw$') { Show-KeyWatch }
            elseif ($choiceRaw -match '^(\d+)([edip])$') {
                $n = [int]$Matches[1]
                $op = $Matches[2].ToLower()
                if ($n -ge $keys.Count) { Set-Status "❌ No key [$n]." Red }
                elseif ($op -eq "e") { Edit-KeyComment $n $keys[$n] }
                elseif ($op -eq "i") { Install-KeyOnChosenHost $keys[$n] }
                elseif ($op -eq "p") { Set-KeyPassphrase $n $keys[$n] }
                else { Remove-Key $n $keys[$n] }
            }
            elseif ($choiceRaw -ne "") {
                Set-Status "❌ Invalid choice. Try e.g. 0e, 0p, 0d, 0i, ka or x." Red
            }
        } catch {
            Set-Status "❌ $($_.Exception.Message)" Red
        }
    }
}

if ($KeyMode) {
    Show-KeyManager
    exit
}

# --- Copy files from a host with scp (main menu <n>c) ---
# Up to 9 recent paths per prompt are remembered in ssh-config-menu.scp:
#   user@host#copySources##pushDestinations   paths on that server, per host
#   *local*#copyDestinations#pushSources      paths on this PC, shared by all hosts
# Each field is a list, newest first, separated by "|". '%', '#' and '|' inside
# a path are stored URL-style as %25, %23 and %7C, so paths can contain them
# (and spaces) without breaking the format. Files from before the lists
# existed (one path per field, PC paths per host) are still read.
$ScpHistoryFile = "$ConfigFile.scp"
$ScpSharedKey = "*local*"
$RecentPathCount = 9

function ConvertTo-HistoryField   { param($t) return ((($t -replace '%', '%25') -replace '#', '%23') -replace '\|', '%7C') }
function ConvertFrom-HistoryField { param($t) return ((($t -replace '%7C', '|') -replace '%23', '#') -replace '%25', '%') }

function ConvertTo-HistoryList {
    param($list)
    return ((@($list) | Where-Object { $_ } | ForEach-Object { ConvertTo-HistoryField "$_" }) -join '|')
}
function ConvertFrom-HistoryList {
    param($text)
    return @("$text" -split '\|' | Where-Object { $_ } | ForEach-Object { ConvertFrom-HistoryField $_ })
}

# Newest first, no repeats, at most $RecentPathCount.
function Select-RecentPaths {
    param($list)
    $out = @()
    foreach ($p in @($list)) {
        if ($p -and $out -cnotcontains $p -and $out.Count -lt $RecentPathCount) { $out += $p }
    }
    return $out
}

# Puts $path at the top of $list (moving it if it's already there).
function Add-RecentPath {
    param($list, $path)
    return (Select-RecentPaths (@($path) + @($list)))
}

# Escape a remote path for scp: backslash before anything that isn't a plain
# path character, so spaces, '#', quotes etc. reach the server literally.
# Both of scp's modes (old remote-shell and newer SFTP) understand this.
# Wildcards * ? [ ] are left alone so they still match, and ~ so it still
# means the home folder.
function ConvertTo-ScpRemotePath {
    param($path)
    return ($path -replace '([^A-Za-z0-9._/~*?\[\]+,=:@%^-])', '\$1')
}

function Get-DownloadsFolder {
    # The real Downloads folder, even if it has been moved (e.g. to OneDrive).
    try {
        $folders = Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders" -ErrorAction Stop
        $path = $folders.'{374DE290-123F-4565-9164-39C4925E467B}'
        if ($path -and (Test-Path -LiteralPath $path)) { return $path }
    } catch { }
    return "$env:USERPROFILE\Downloads"
}

# A path on this PC: "Downloads\..." -> the real Downloads folder; other
# relative paths are relative to the user profile; full paths (C:\...,
# \\server\...) are kept. Used for copy destinations and push sources.
function Resolve-LocalPath {
    param($path)
    $d = $path -replace '/', '\'
    $d = $d -replace '\\\.$', ''          # "folder\." means "into folder"
    if ($d -match '^(?i)downloads(\\|$)') {
        $d = (Get-DownloadsFolder) + $d.Substring(9)
    } elseif ($d -notmatch '^[A-Za-z]:' -and $d -notmatch '^\\\\') {
        $d = "$env:USERPROFILE\$d"
    }
    return $d.TrimEnd('\')
}

# Returns the lists for one host: Source / PushDestination (that server's
# paths) and Destination / PushSource (this PC's paths, shared by all hosts).
function Get-ScpHistory {
    param($target)
    $rec = @{ Source = @(); Destination = @(); PushSource = @(); PushDestination = @() }
    if (-not (Test-Path -LiteralPath $ScpHistoryFile)) { return $rec }
    $shared = $null
    $allDest = @()
    $allPushSource = @()
    foreach ($l in @(Get-Content -LiteralPath $ScpHistoryFile)) {
        $parts = $l -split '#'
        if ($parts[0] -eq $ScpSharedKey -and $parts.Count -ge 3) { $shared = $parts; continue }
        if ($parts.Count -ne 3 -and $parts.Count -ne 5) { continue }
        $allDest += @(ConvertFrom-HistoryList $parts[2])
        if ($parts.Count -eq 5) { $allPushSource += @(ConvertFrom-HistoryList $parts[3]) }
        if ($parts[0] -eq $target) {
            $rec.Source = @(ConvertFrom-HistoryList $parts[1])
            if ($parts.Count -eq 5) { $rec.PushDestination = @(ConvertFrom-HistoryList $parts[4]) }
        }
    }
    if ($shared) {
        $rec.Destination = @(ConvertFrom-HistoryList $shared[1])
        $rec.PushSource = @(ConvertFrom-HistoryList $shared[2])
    } else {
        # From before PC paths were shared: start from every host's PC paths.
        $rec.Destination = @(Select-RecentPaths $allDest)
        $rec.PushSource = @(Select-RecentPaths $allPushSource)
    }
    return $rec
}

function Save-ScpHistory {
    param($target, $rec)
    $out = @()
    if (Test-Path -LiteralPath $ScpHistoryFile) {
        foreach ($l in @(Get-Content -LiteralPath $ScpHistoryFile)) {
            $key = ($l -split '#')[0]
            if ($key -ne $target -and $key -ne $ScpSharedKey) { $out += $l }
        }
    }
    $out += "$target#$(ConvertTo-HistoryList $rec.Source)###$(ConvertTo-HistoryList $rec.PushDestination)"
    $out += "$ScpSharedKey#$(ConvertTo-HistoryList $rec.Destination)#$(ConvertTo-HistoryList $rec.PushSource)"
    Set-Content -LiteralPath $ScpHistoryFile -Value $out
}

function Read-PathField {
    param($label, $default, $hint)
    while ($true) {
        $answer = (Read-Host ("  {0,-12} [{1}]" -f $label, $default)).Trim()
        # A path pasted with Explorer's "Copy as path", or a file dragged into
        # the window, arrives in quotes: drop them.
        if ($answer -match '^"(.*)"$' -or $answer -match "^'(.*)'$") { $answer = $Matches[1] }
        if ($answer -eq "") { $answer = $default }
        if ($answer -eq "") {
            Write-Host "    ❌ $label is required. $hint" -ForegroundColor Red
            continue
        }
        return $answer
    }
}

# Prompt with the recent paths: [1] = type a new one, [2]... = reuse that one,
# Enter = [2], the most recent. A path typed straight in works too (for one
# that's just a number, pick 1 first). With no history yet, $suggested (if
# any) is offered as [2] instead.
# Picking a path by number asks Enter (use it) / e (edit) / b (back to the menu).
# Returns $null for b: the caller cancels and goes back to the menu.
# After picking a recent path by number: Enter = use it (y also works),
# e = edit it, b = back to the menu ($null; n also works). Read-Host can't
# put editable text on the line, so "edit"
# copies the path to the clipboard to paste (Ctrl+V or right-click), change and
# press Enter; Enter alone keeps it as it was.
function Confirm-RecentPath {
    param($label, $path, $hint)
    while ($true) {
        $answer = (Read-Host "  Use $($path)?  Enter = use, e = edit, b = back to the menu").Trim().ToLower()
        if ($answer -eq "" -or $answer -eq "y" -or $answer -eq "yes") { return $path }
        if ($answer -eq "b" -or $answer -eq "n" -or $answer -eq "no") { return $null }
        if ($answer -eq "e") {
            $copied = $true
            try { Set-Clipboard -Value $path -ErrorAction Stop } catch { $copied = $false }
            if ($copied) {
                Write-Host "    📋 Copied to the clipboard: paste it (Ctrl+V or right-click), change it, then press Enter." -ForegroundColor DarkGray
            } else {
                Write-Host "    Type the changed path, or press Enter to keep it." -ForegroundColor DarkGray
            }
            return (Read-PathField $label $path $hint)
        }
        Write-Host "    ❌ Press Enter to use it, or type e or b." -ForegroundColor Red
    }
}

function Read-RecentPath {
    param($label, $recent, $hint, $suggested)
    $list = @(@($recent) | Where-Object { $_ })
    $mark = "   ← last used"
    if ($list.Count -eq 0 -and $suggested) {
        $list = @($suggested)
        $mark = "   ← suggested"
    }
    if ($list.Count -eq 0) { return (Read-PathField $label "" $hint) }

    Write-Host "  $label (recent):"
    Write-Host "    [1] enter a new path"
    for ($i = 0; $i -lt $list.Count; $i++) {
        $note = if ($i -eq 0) { $mark } else { "" }
        Write-Host ("    [{0}] {1}{2}" -f ($i + 2), $list[$i], $note)
    }
    while ($true) {
        $answer = (Read-Host ("  {0,-12} [2]" -f $label)).Trim()
        if ($answer -match '^"(.*)"$' -or $answer -match "^'(.*)'$") { $answer = $Matches[1] }
        if ($answer -eq "") { return $list[0] }
        if ($answer -eq "1") { return (Read-PathField $label "" $hint) }
        if ($answer -match '^\d+$') {
            $n = [int]$answer
            if ($n -ge 2 -and $n -le $list.Count + 1) { return (Confirm-RecentPath $label $list[$n - 2] $hint) }
            Write-Host "    ❌ Enter 1 to $($list.Count + 1), or type a path." -ForegroundColor Red
            continue
        }
        return $answer
    }
}

# When a local path doesn't exist, show what does: walk up to the nearest
# folder that exists and list entries starting like the missing part (or,
# without -CloseOnly, everything there if nothing starts like it).
# Each suggestion is the path as typed with the missing part swapped for a
# real name, so it can be copied and pasted straight back in.
function Show-NearbyPaths {
    param($path, $typed, [switch]$CloseOnly)
    $parent = Split-Path -Path $path -Parent
    $missing = Split-Path -Path $path -Leaf
    $rest = ""          # what was typed after the missing part, e.g. "\*"
    while ($parent -and -not (Test-Path -LiteralPath $parent -PathType Container)) {
        $rest = "\$missing$rest"
        $missing = Split-Path -Path $parent -Leaf
        $parent = Split-Path -Path $parent -Parent
    }
    if (-not $parent) { return }

    # The typed path up to the missing part, in the user's own form
    # ("Downloads\..." rather than C:\Users\...). Slashes become backslashes;
    # a trailing "\." or "\" is kept so the suggestion means the same thing.
    $t = $typed -replace '/', '\'
    $trail = ""
    if ($t -match '\\\.$') { $t = $t.Substring(0, $t.Length - 2); $trail = "\." }
    elseif ($t.EndsWith('\')) { $t = $t.TrimEnd('\'); $trail = "\" }
    $segs = @($t -split '\\')
    $tail = 1 + @(($rest -split '\\') | Where-Object { $_ -ne "" }).Count
    $prefix = ""
    if ($segs.Count -gt $tail) { $prefix = (($segs | Select-Object -First ($segs.Count - $tail)) -join '\') + '\' }

    $stem = $missing -replace '[*?\[\]].*$', ''
    if ($stem.Length -gt 3) { $stem = $stem.Substring(0, 3) }
    $all = @(Get-ChildItem -LiteralPath $parent -ErrorAction SilentlyContinue | Sort-Object Name)
    if ($rest) { $all = @($all | Where-Object { $_.PSIsContainer }) }   # more path follows: folders only
    $close = @()
    if ($stem) { $close = @($all | Where-Object { $_.Name -like "$stem*" }) }
    if ($close.Count -gt 0) {
        $show = $close
        $label = "Close matches in $parent"
    } elseif (-not $CloseOnly -and $all.Count -gt 0) {
        $show = $all
        $label = "In $parent"
    } else {
        return
    }
    Write-Host "    $($label):" -ForegroundColor Yellow
    foreach ($item in ($show | Select-Object -First 15)) {
        Write-Host "      $prefix$($item.Name)$rest$trail" -ForegroundColor Yellow
    }
    if ($show.Count -gt 15) { Write-Host "      ... and $($show.Count - 15) more" -ForegroundColor Yellow }
}

function Copy-FromHost {
    param($index, $entry)
    $target = "$($entry.Username)@$($entry.Host)"
    $hist = Get-ScpHistory $target
    # Suggested the first time, before there's any history: the entry's start
    # folder, and Downloads.
    $sugSource = if ($entry.Folder) { ($entry.Folder.TrimEnd('/')) + "/*" } else { "" }

    Write-Host "`n📥 Copy files from [$index] $target to this PC  (press Enter to accept the value shown)" -ForegroundColor Cyan
    Write-Host "   Source on the host: a file, a wildcard, or a folder ending in /" -ForegroundColor DarkGray
    Write-Host "     /home/user/thefile.txt    /home/user/*2026-11-01.log    /home/user/*    /home/user/logs/" -ForegroundColor DarkGray
    Write-Host "   Destination on this PC: Downloads\... is your Downloads folder; other paths are relative to $env:USERPROFILE" -ForegroundColor DarkGray
    Write-Host "     You can paste a path (Explorer: Shift+right-click, Copy as path) or drag a folder into this window.`n" -ForegroundColor DarkGray

    $source = Read-RecentPath "Source" $hist.Source "e.g. /home/user/*.log" $sugSource
    if ($null -eq $source) { Set-Status "Copy cancelled." DarkGray; return }
    $dest = Read-RecentPath "Destination" $hist.Destination "e.g. Downloads\" "Downloads\"
    if ($null -eq $dest) { Set-Status "Copy cancelled." DarkGray; return }
    $localDir = Resolve-LocalPath $dest

    # Remember what was typed even if the copy is then cancelled, so <n>c
    # brings it back (as the most recent) to correct.
    $hist.Source = @(Add-RecentPath $hist.Source $source)
    $hist.Destination = @(Add-RecentPath $hist.Destination $dest)
    Save-ScpHistory $target $hist

    # Check step: show the full local path, where a folder typo shows up.
    $newDir = -not (Test-Path -LiteralPath $localDir)
    $note = if ($newDir) { "   (will be created)" } else { "" }
    Write-Host "`n  Copy  $($target):$source"
    Write-Host "  to    $localDir$note"
    if ($newDir) { Show-NearbyPaths $localDir $dest -CloseOnly }
    if (-not (Confirm-YesNo "Copy? (y/N)")) {
        Set-Status "Copy cancelled. Nothing was copied or created; $($index)c brings your entries back to correct." DarkGray
        return
    }

    # Only create the folder once the copy is confirmed.
    if ($newDir) {
        New-Item -ItemType Directory -Path $localDir -Force | Out-Null
        Write-Host "  📁 Created $localDir"
    }

    # A source ending in / copies the whole folder (recursive). A wildcard
    # copies matching files only; folders it matches are skipped by scp.
    $scpArgs = @("-i", $entry.KeyPath) + @(Get-SshExtraArgs $entry -Scp)
    if ($source.EndsWith("/")) { $scpArgs += "-r" }
    # No trailing \ on the folder: with a space in the path, Windows PowerShell
    # quotes it and \" would be read as an escaped quote. The folder exists, so
    # scp copies into it.
    $scpArgs += @("$($target):$(ConvertTo-ScpRemotePath $source)", $localDir)
    $cmdText = "scp " + (($scpArgs | ForEach-Object { if ($_ -match '\s') { "`"$_`"" } else { $_ } }) -join ' ')

    Write-Host "`n  Running: $cmdText`n" -ForegroundColor DarkGray
    & scp @scpArgs
    $code = $LASTEXITCODE

    if ($code -ne 0) {
        Write-Host "`nPress Enter to continue..."
        [void](Read-Host)
        Set-Status "❌ scp reported a problem (exit code $code). See its messages above.`nRunning: $cmdText" Red
        return
    }
    if (Confirm-YesNo "Open $localDir in Explorer? (y/N)") {
        Start-Process explorer.exe $localDir
    }
    Set-Status "📥 Copied $($target):$source to $localDir`nRunning: $cmdText" Cyan
}

# --- Push files from this PC to a host with scp (main menu <n>p) ---
function Send-ToHost {
    param($index, $entry)
    $target = "$($entry.Username)@$($entry.Host)"
    $rec = Get-ScpHistory $target
    # No suggested source the first time: pressing Enter must never upload a
    # whole folder. Suggested destination: the entry's start folder, or ~/.
    $sugDest = if ($entry.Folder) { ($entry.Folder.TrimEnd('/')) + "/" } else { "~/" }
    $firstAsk = $true
    $defSource = ""

    Write-Host "`n📤 Push files from this PC to [$index] $target  (press Enter to accept the value shown)" -ForegroundColor Cyan
    Write-Host "   Source on this PC: a file, a wildcard, or a folder ending in \   (- to cancel)" -ForegroundColor DarkGray
    Write-Host "     Downloads\report.txt    Downloads\*2026-11-01.log    Downloads\wireshark\*    Downloads\wireshark\" -ForegroundColor DarkGray
    Write-Host "     Downloads\... is your Downloads folder; other paths are relative to $env:USERPROFILE" -ForegroundColor DarkGray
    Write-Host "     You can paste a path (Explorer: Shift+right-click, Copy as path) or drag a file into this window." -ForegroundColor DarkGray
    Write-Host "   Destination on the host: an existing folder, e.g. ~/ or /home/user/uploads/" -ForegroundColor DarkGray
    Write-Host "   Files with the same name on the host are overwritten.`n" -ForegroundColor DarkGray

    while ($true) {
        # First time round: the recent list. After "Nothing matches": the path
        # just typed, to correct.
        if ($firstAsk) {
            $source = Read-RecentPath "Source" $rec.PushSource "e.g. Downloads\report.txt" ""
            $firstAsk = $false
        } else {
            $source = Read-PathField "Source" $defSource "e.g. Downloads\report.txt"
        }
        if ($null -eq $source -or $source -eq "-") {
            Set-Status "Push cancelled." DarkGray
            return
        }
        $defSource = $source
        $recursive = $source -match '[\\/]$'
        $localPath = Resolve-LocalPath $source
        $items = @()
        if ($recursive) {
            if (Test-Path -LiteralPath $localPath -PathType Container) { $items = @($localPath) }
            else { Write-Host "    ❌ No folder $localPath" -ForegroundColor Red; Show-NearbyPaths $localPath $source; continue }
        } elseif ($localPath -match '[*?]') {
            # Windows doesn't expand wildcards for scp, so find the files here.
            $items = @(Get-ChildItem -Path $localPath -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
        } elseif (Test-Path -LiteralPath $localPath -PathType Leaf) {
            $items = @($localPath)
        } elseif (Test-Path -LiteralPath $localPath -PathType Container) {
            Write-Host "    ❌ $localPath is a folder: end it with \ to send the whole folder, or add \* for just its files." -ForegroundColor Red
            continue
        }
        if ($items.Count -eq 0) {
            Write-Host "    ❌ Nothing matches $localPath" -ForegroundColor Red
            Show-NearbyPaths $localPath $source
            continue
        }
        break
    }
    $dest = Read-RecentPath "Destination" $rec.PushDestination "e.g. ~/" $sugDest
    if ($null -eq $dest) { Set-Status "Push cancelled." DarkGray; return }

    if ($recursive) {
        Write-Host "`n  Sending the folder $localPath (with subfolders)"
    } else {
        Write-Host "`n  Sending $($items.Count) file(s):"
        $items | Select-Object -First 10 | ForEach-Object { Write-Host "    $_" }
        if ($items.Count -gt 10) { Write-Host "    ... and $($items.Count - 10) more" }
    }
    if (-not (Confirm-YesNo "Send to $($target):$($dest)? (y/N)")) {
        Set-Status "Push cancelled." DarkGray
        return
    }

    $extraScp = @(Get-SshExtraArgs $entry -Scp)
    $scpArgs = @("-i", $entry.KeyPath) + $extraScp
    if ($recursive) { $scpArgs += "-r" }
    $scpArgs += $items
    $scpArgs += "$($target):$(ConvertTo-ScpRemotePath $dest)"
    if ($items.Count -gt 3) {
        $cmdText = "scp -i $($entry.KeyPath) $($extraScp -join ' ') <$($items.Count) files> $($target):$dest"
    } else {
        $cmdText = "scp " + (($scpArgs | ForEach-Object { if ($_ -match '\s') { "`"$_`"" } else { $_ } }) -join ' ')
    }

    Write-Host "`n  Running: $cmdText`n" -ForegroundColor DarkGray
    & scp @scpArgs
    $code = $LASTEXITCODE

    $rec.PushSource = @(Add-RecentPath $rec.PushSource $source)
    $rec.PushDestination = @(Add-RecentPath $rec.PushDestination $dest)
    Save-ScpHistory $target $rec

    if ($code -ne 0) {
        Write-Host "`nPress Enter to continue..."
        [void](Read-Host)
        Set-Status "❌ scp reported a problem (exit code $code). See its messages above. Does the folder exist on the host?`nRunning: $cmdText" Red
        return
    }
    $what = if ($recursive) { "the folder $localPath" } else { "$($items.Count) file(s)" }
    Set-Status "📤 Sent $what to $($target):$dest`nRunning: $cmdText" Cyan
}

# --- Server check (kc): what each server accepts, and whether a stronger key
# type could be used. Report written to %TEMP% and opened in Notepad. ---
# Per host it runs `ssh -vv -o BatchMode=yes -o ConnectTimeout=5 ... exit`:
# BatchMode never prompts (no password or passphrase), and the information we
# need is exchanged before login, so it's there even if the login fails.
#   server-sig-algs=<...>          key types the server accepts for logging in
#   peer server KEXINIT proposal,
#     then "KEX algorithms: ..."   key exchange methods the server offers
#   kex: algorithm: ...            key exchange this connection used
$PQKexPattern = '(?i)(mlkem|sntrup|kyber)'

function Get-ServerInfo {
    param($entry)
    $target = "$($entry.Username)@$($entry.Host)"
    $lines = @()
    try {
        $extra = @(Get-SshExtraArgs $entry)
        $lines = @(& ssh -vv -o BatchMode=yes -o ConnectTimeout=5 -i $entry.KeyPath @extra $target exit 2>&1 | ForEach-Object { "$_" })
    } catch {
        return @{ Error = $_.Exception.Message }
    }
    $info = @{ SigAlgs = @(); ServerKex = @(); KexUsed = ""; HostKeyAlg = ""; Error = "" }
    $inServerProposal = $false
    foreach ($l in $lines) {
        if ($l -match 'server-sig-algs=<([^>]*)>') { $info.SigAlgs = @($Matches[1] -split ',' | Where-Object { $_ }) }
        if ($l -match 'peer server KEXINIT proposal') { $inServerProposal = $true; continue }
        if ($inServerProposal -and $l -match 'KEX algorithms: (.*)$') {
            $info.ServerKex = @($Matches[1].Trim() -split ',' | Where-Object { $_ })
            $inServerProposal = $false
        }
        if ($l -match 'kex: algorithm: (\S+)') { $info.KexUsed = $Matches[1] }
        if ($l -match 'kex: host key algorithm: (\S+)') { $info.HostKeyAlg = $Matches[1] }
    }
    $joined = $lines -join "`n"
    if ($joined -match 'Host key verification failed') {
        # Checked first: the key exchange is agreed *before* the host key is
        # rejected, so KexUsed is set but server-sig-algs never arrives.
        $info.Error = "host key not yet accepted: connect once (pick its number) and accept it, then run kc again"
    } elseif (-not $info.KexUsed) {
        # Never got as far as agreeing a key exchange: say why if we can tell.
        if ($joined -match '(?i)timed out') { $info.Error = "couldn't connect (timed out): is the host up, and are you on its network or VPN?" }
        elseif ($joined -match '(?i)Could not resolve hostname') { $info.Error = "couldn't connect (host name not found)" }
        elseif ($joined -match '(?i)Connection refused') { $info.Error = "couldn't connect (connection refused)" }
        else { $info.Error = "couldn't connect" }
    }
    return $info
}

# The key type an entry uses, as the server would name it: the first word of
# its .pub file, e.g. ecdsa-sha2-nistp384.
function Get-EntryKeyType {
    param($entry)
    $pub = "$($entry.KeyPath).pub"
    if (-not (Test-Path -LiteralPath $pub)) { return "" }
    $first = "$(Get-Content -LiteralPath $pub -TotalCount 1)"
    return ($first -split ' ')[0]
}

# Recommended key types, strongest first: plain ML-DSA-87 (CNSA 2.0) if this
# PC can make it, then ECDSA P-384 (CNSA 1.0).
function Get-RecommendedKeyTypes {
    $local = @(Get-PlainKeyTypes)
    $rec = @($local | Where-Object { $_ -match '(?i)ml-?dsa-?87' -and $_ -notmatch '(?i)(ed25519|ed448|ecdsa|nistp\d+|rsa)' })
    if ($local -contains "ecdsa-sha2-nistp384") { $rec += "ecdsa-sha2-nistp384" }
    return $rec
}

function Get-KeyTypeDescription {
    param($t)
    if ($t -eq "ecdsa-sha2-nistp384") { return "P-384, CNSA 1.0" }
    if ($t -match '(?i)ml-?dsa-?87') { return "ML-DSA-87, CNSA 2.0" }
    return ""
}

# Checks one entry and returns its report lines plus a verdict
# (ok / upgrade / unknown / error) for the summary.
function Get-ServerCheckReport {
    param($index, $entry, $recommended, $localKex)
    $target = "$($entry.Username)@$($entry.Host)"
    $out = @("[$index] $target ($($entry.Alias))")
    $info = Get-ServerInfo $entry
    if ($info.Error) {
        $out += "    ⚠️ $($info.Error)"
        return @{ Lines = $out; Verdict = "error" }
    }

    $mine = Get-EntryKeyType $entry
    $mineText = if ($mine) { "$mine  ($($entry.Keyname))" } else { "unknown: no $($entry.Keyname).pub in $sshDir" }
    $out += "    Your key            $mineText"

    $verdict = "unknown"
    if ($info.SigAlgs.Count -eq 0) {
        $out += "    Server accepts      can't tell (the server doesn't list them; older servers don't)"
    } else {
        $out += "    Server accepts      $($info.SigAlgs -join ', ')"
        $best = ""
        foreach ($r in $recommended) {
            if ($info.SigAlgs -contains $r) { $best = $r; break }
        }
        $desc = Get-KeyTypeDescription $best
        if (-not $best) {
            $out += "    → None of the recommended key types ($($recommended -join ', ')) is accepted by this server."
        } elseif ($mine -eq $best) {
            $out += "    ✅ Already using the recommended key type ($best, $desc)"
            $verdict = "ok"
        } else {
            $out += "    → UPGRADE POSSIBLE: $best ($desc). Create it with ka, then install it with $($index)i."
            $verdict = "upgrade"
        }
        $pqKeys = @($info.SigAlgs | Where-Object { $_ -match $PQKeyPattern })
        if ($pqKeys.Count -gt 0) { $out += "    Post-quantum keys   the server accepts: $($pqKeys -join ', ')" }
    }

    $out += "    Key exchange used   $($info.KexUsed)"
    $serverPQ = @($info.ServerKex | Where-Object { $_ -match $PQKexPattern })
    if ($info.KexUsed -match $PQKexPattern) {
        $out += "    ✅ Post-quantum key exchange in use"
    } elseif ($serverPQ.Count -gt 0) {
        $usable = @($serverPQ | Where-Object { $localKex -contains $_ })
        if ($usable.Count -gt 0) {
            $out += "    Server also offers  $($serverPQ -join ', ') (post-quantum; your OpenSSH supports it, so check your ssh settings)"
        } else {
            $out += "    Server also offers  $($serverPQ -join ', ') (post-quantum: your OpenSSH can't use it yet)"
        }
    } else {
        $out += "    Server offers no post-quantum key exchange"
    }
    return @{ Lines = $out; Verdict = $verdict }
}

# <n>kc: the same check for one host, shown on screen.
function Show-OneServerCheck {
    param($index, $entry)
    Write-Host "`n🛡️ Checking [$index] $($entry.Username)@$($entry.Host) (up to 5 seconds)...`n" -ForegroundColor Cyan
    $localKex = @()
    try { $localKex = @(& ssh -Q kex 2>$null) } catch { }
    $r = Get-ServerCheckReport $index $entry @(Get-RecommendedKeyTypes) $localKex
    foreach ($l in $r.Lines) { Write-Host "  $l" }
    Write-Host "`nPress Enter to return to the menu..."
    [void](Read-Host)
    $verdicts = @{ ok = "already using the recommended key type"; upgrade = "a stronger key type can be used"; unknown = "can't tell which key types it accepts"; error = "couldn't check" }
    Set-Status "🛡️ [$index] $($entry.Username)@$($entry.Host): $($verdicts[$r.Verdict])." Cyan
}

function Show-ServerCheck {
    $entries = @(Build-MenuItems $hosts $sshDir)
    $recommended = @(Get-RecommendedKeyTypes)
    $localKex = @()
    try { $localKex = @(& ssh -Q kex 2>$null) } catch { }
    $ver = ""
    try { $ver = "$(@(& ssh -V 2>&1) | Select-Object -First 1)" } catch { }

    $report = @(
        "windows-ssh server check — $(Get-Date -Format 'yyyy-MM-dd HH:mm') — $ver",
        "Recommended key types, strongest first: $($recommended -join ', ')",
        ""
    )
    $counts = @{ ok = 0; upgrade = 0; unknown = 0; error = 0 }
    $checked = 0
    Write-Host "`n🛡️ Checking each server (up to 5 seconds each)..." -ForegroundColor Cyan
    for ($i = 0; $i -lt $entries.Count; $i++) {
        $e = $entries[$i]
        if ($e.IsSeparator) { continue }
        Write-Host "   [$i] $($e.Username)@$($e.Host)"
        $r = Get-ServerCheckReport $i $e $recommended $localKex
        $report += $r.Lines
        $report += ""
        $counts[$r.Verdict]++
        $checked++
    }
    $summary = "Summary: $checked checked · $($counts.upgrade) can upgrade · $($counts.ok) already recommended · $($counts.unknown) can't tell · $($counts.error) couldn't check"
    $report += $summary

    $file = "$env:TEMP\windows-ssh-server-check.txt"
    Set-Content -LiteralPath $file -Value $report -Encoding UTF8
    Start-Process notepad.exe -ArgumentList "`"$file`""
    Set-Status "🛡️ Server check report opened in Notepad ($file). $summary" Cyan
}

# --- Import from an OpenSSH config file (import) ---
# Reads %USERPROFILE%\.ssh\config, or a config copied from Linux / macOS, and
# turns each simple Host block into a menu entry:
#   HostName, User, IdentityFile (file name only), Port -> port=,
#   ProxyJump <imported Host> -> jump=<its alias>,
#   "# windows-ssh: alias/folder/keys" comments (from our own export),
#   "# ----- Label" comments and "# Tags:" lines -> separators.
# Skipped, and listed: Host * / wildcard / multi-name blocks, Match blocks,
# Include lines (not followed). Options before the first Host and in
# "Host *" blocks are used as defaults for what a host block doesn't set.
function Read-SshConfigFile {
    param($path)
    $blocks = @()
    $skipped = @()
    $keysComment = @()
    $defaults = @{}
    $cur = $null            # the block being read; @{ Kind = host / defaults / skip }
    $pendingSep = ""        # separator to put before the next host
    $currentTag = ""
    foreach ($raw in @(Get-Content -LiteralPath $path)) {
        $line = $raw.Trim()
        if ($line -eq "") { continue }
        if ($line.StartsWith("#")) {
            $c = $line.TrimStart('#').Trim()
            if ($c -match '^windows-ssh: keys (.*)$') { $keysComment = @($Matches[1] -split '\s+' | Where-Object { $_ }); continue }
            if ($c -match '^windows-ssh: alias (.*)$' -and $cur -and $cur.Kind -eq "host") { $cur.Alias = $Matches[1].Trim(); continue }
            if ($c -match '^windows-ssh: folder (.*)$' -and $cur -and $cur.Kind -eq "host") { $cur.Folder = $Matches[1].Trim(); continue }
            if ($c -match '^-----') { $pendingSep = $c; $currentTag = ($c -replace '^-+', '' -replace '-+$', '').Trim(); continue }
            if ($c -match '^(?i)Tags:\s*(.*)$') {
                $tag = (($Matches[1] -split ',')[0]).Trim()
                if ($tag -and $tag -ne $currentTag -and -not $pendingSep) { $pendingSep = "----- $tag" }
                if ($tag) { $currentTag = $tag }
                continue
            }
            continue
        }
        # "Keyword value" or "Keyword=value"
        if ($line -notmatch '^(\S+?)(\s*=\s*|\s+)(.*)$') { continue }
        $kw = $Matches[1].ToLower()
        $val = $Matches[3].Trim()
        if ($val -match '^"(.*)"$') { $val = $Matches[1] }

        if ($kw -eq "host") {
            $names = @($val -split '\s+' | Where-Object { $_ })
            if ($names.Count -eq 1 -and $names[0] -eq "*") {
                $cur = @{ Kind = "defaults" }
            } elseif ($names.Count -ne 1 -or $val -match '[*?!]') {
                $skipped += "Host $val (wildcards or several names)"
                $cur = @{ Kind = "skip" }
            } else {
                $cur = @{ Kind = "host"; Name = $names[0]; Alias = $names[0]; Folder = ""; Opts = @{}; Sep = $pendingSep }
                $pendingSep = ""
                $blocks += $cur
            }
            continue
        }
        if ($kw -eq "match") {
            if ($val -ne "all") { $skipped += "Match $val" }
            $cur = @{ Kind = "skip" }
            continue
        }
        if ($kw -eq "include") { $skipped += "Include $val (not followed)"; continue }
        # First value wins, as in OpenSSH.
        if (-not $cur -or $cur.Kind -eq "defaults") {
            if ($null -eq $defaults[$kw]) { $defaults[$kw] = $val }
        } elseif ($cur.Kind -eq "host") {
            if ($null -eq $cur.Opts[$kw]) { $cur.Opts[$kw] = $val }
        }
    }
    return @{ Blocks = $blocks; Skipped = $skipped; Keys = $keysComment; Defaults = $defaults }
}

# The file name from an IdentityFile value (~/.ssh/id_x, C:\...\id_x, %d/.ssh/id_x).
function Get-KeyNameFromPath {
    param($p)
    if (-not $p) { return "" }
    return (($p -replace '\\', '/') -split '/')[-1]
}

# Turns parsed blocks into menu entries (lines) plus notes for the preview.
function ConvertFrom-SshConfigBlocks {
    param($parsed)
    $byName = @{}
    foreach ($b in $parsed.Blocks) { if ($null -eq $byName[$b.Name]) { $byName[$b.Name] = $b } }
    $entries = @()
    $notes = @()
    foreach ($b in $parsed.Blocks) {
        $get = { param($k) if ($null -ne $b.Opts[$k]) { $b.Opts[$k] } else { $parsed.Defaults[$k] } }
        $hostName = & $get "hostname"
        if (-not $hostName) { $hostName = $b.Name }
        $user = & $get "user"
        if (-not $user) { $user = $env:USERNAME; $notes += "$($b.Name): no User, so $user is used" }
        $key = Get-KeyNameFromPath (& $get "identityfile")
        if (-not $key) { $key = "-"; $notes += "$($b.Name): no IdentityFile; set its key later with e" }
        $port = & $get "port"
        if ($port -eq "22") { $port = "" }
        $jump = ""
        $pj = & $get "proxyjump"
        if ($pj -and $pj -ne "none") {
            if ($null -ne $byName[$pj]) { $jump = $byName[$pj].Alias }
            else { $notes += "$($b.Name): ProxyJump $pj isn't one of the imported hosts, so it's left out" }
        }
        $alias = ($b.Alias -replace '#', '')
        $entries += @{ Sep = $b.Sep; Alias = $alias; Line = (ConvertTo-EntryLine $alias $hostName $user $key $b.Folder $port $jump); Key = $key; Target = "$user@$hostName" }
    }
    return @{ Entries = $entries; Notes = $notes }
}

# Asks which keys to preload. Starts ticked: the "# windows-ssh: keys" list if
# the config has one, otherwise every key found in the .ssh folder.
function Select-ImportKeys {
    param($keyNames, $fromComment, $hostCounts)
    $keys = @($keyNames | Where-Object { $_ -and $_ -ne "-" })
    if ($keys.Count -eq 0) { return @() }
    $ticked = @{}
    foreach ($k in $keys) {
        $found = Test-Path -LiteralPath "$sshDir\$k"
        if ($fromComment.Count -gt 0) { $ticked[$k] = ($fromComment -contains $k) } else { $ticked[$k] = $found }
    }
    while ($true) {
        Write-Host "`n🔑 Keys used by the imported hosts. Which should .\ssh.ps1 add preload into ssh-agent?" -ForegroundColor Cyan
        for ($i = 0; $i -lt $keys.Count; $i++) {
            $k = $keys[$i]
            $box = if ($ticked[$k]) { "[x]" } else { "[ ]" }
            $n = $hostCounts[$k]
            $warn = if (Test-Path -LiteralPath "$sshDir\$k") { "" } else { "   ⚠️ not found in $sshDir" }
            Write-Host ("   {0} {1,2}  {2,-28} used by {3} host(s){4}" -f $box, ($i + 1), $k, $n, $warn)
        }
        $answer = (Read-Host "   Type numbers to switch them on or off (e.g. 3, or 1 3), Enter to accept").Trim()
        if ($answer -eq "") { break }
        foreach ($t in ($answer -split '[\s,]+')) {
            if ($t -match '^\d+$' -and [int]$t -ge 1 -and [int]$t -le $keys.Count) {
                $k = $keys[[int]$t - 1]
                $ticked[$k] = -not $ticked[$k]
            }
        }
    }
    return @($keys | Where-Object { $ticked[$_] })
}

function Invoke-Import {
    Write-Host "`n📥 Import hosts from an OpenSSH config file" -ForegroundColor Cyan
    Write-Host "   Your own $SshConfigFile, or a config copied from Linux / macOS (e.g. Downloads\config)." -ForegroundColor DarkGray
    $pathIn = Read-PathField "Config file" $SshConfigFile "e.g. Downloads\config"
    $path = if ($pathIn -eq $SshConfigFile) { $pathIn } else { Resolve-LocalPath $pathIn }
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        Set-Status "❌ No file $path" Red
        return
    }
    $parsed = Read-SshConfigFile $path
    $conv = ConvertFrom-SshConfigBlocks $parsed
    $entries = @($conv.Entries)
    if ($entries.Count -eq 0) {
        Set-Status "No Host entries to import from $path." Yellow
        return
    }

    # Preview
    Write-Host "`n   $($entries.Count) host(s) found in $($path):"
    foreach ($e in $entries) {
        if ($e.Sep) { Write-Host "     $($e.Sep)" -ForegroundColor DarkGray }
        Write-Host "     $($e.Line)"
    }
    foreach ($s in $parsed.Skipped) { Write-Host "   Skipped: $s" -ForegroundColor DarkGray }
    foreach ($n in $conv.Notes) { Write-Host "   Note: $n" -ForegroundColor Yellow }

    # Add or replace
    $existing = @(Build-MenuItems $hosts $sshDir | Where-Object { -not $_.IsSeparator })
    $mode = "a"
    if ($existing.Count -gt 0) {
        Write-Host "`n   You have $($existing.Count) host(s) in the menu."
        while ($true) {
            $mode = (Read-Host "   a = add these below yours (skipping ones already there), r = replace yours, b = back to the menu").Trim().ToLower()
            if ($mode -eq "a" -or $mode -eq "r") { break }
            if ($mode -eq "b" -or $mode -eq "") { Set-Status "Import cancelled." DarkGray; return }
            Write-Host "    ❌ Type a, r or b." -ForegroundColor Red
        }
    }
    $toAdd = @()
    $dupes = 0
    foreach ($e in $entries) {
        $same = @()
        if ($mode -eq "a") { $same = @($existing | Where-Object { $_.Alias -eq $e.Alias -or "$($_.Username)@$($_.Host)" -eq $e.Target }) }
        if ($same.Count -gt 0) { $dupes++ } else { $toAdd += $e }
    }

    # Keys to preload
    $counts = @{}
    foreach ($e in $toAdd) { if ($null -eq $counts[$e.Key]) { $counts[$e.Key] = 1 } else { $counts[$e.Key]++ } }
    $keyNames = @(@($parsed.Keys) + @($toAdd | ForEach-Object { $_.Key }) | Select-Object -Unique)
    foreach ($k in $keyNames) { if ($null -eq $counts[$k]) { $counts[$k] = 0 } }
    $preload = @(Select-ImportKeys $keyNames $parsed.Keys $counts)

    $summary = "$($toAdd.Count) to add"
    if ($dupes -gt 0) { $summary += ", $dupes already in the menu (skipped)" }
    if ($mode -eq "r") { $summary += ", replacing your $($existing.Count) host(s)" }
    if (-not (Confirm-YesNo "Import ($summary)? (y/N)")) {
        Set-Status "Import cancelled." DarkGray
        return
    }

    # Write: keep the .ssh line, key lines and comments; add the new keys after
    # the key list; drop host lines if replacing; then the imported entries.
    $lines = @(Get-Content -LiteralPath $ConfigFile)
    $out = @()
    $at = 0
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $t = $lines[$i].Trim()
        $isHost = ($t -ne "" -and $t -notmatch '^#' -and $t -match '^[^#]+(#[^#]+){3,6}$')
        if ($mode -eq "r" -and $isHost) { continue }
        $out += $lines[$i]
        if (($t -match '^\.ssh\s*=' -and $at -eq 0) -or (Test-KeyLine $lines[$i])) { $at = $out.Count }
    }
    $newKeys = @($preload | Where-Object { $privateKeys -notcontains $_ })
    $final = @()
    for ($i = 0; $i -lt $out.Count; $i++) {
        if ($i -eq $at) { $final += $newKeys }
        $final += $out[$i]
    }
    if ($at -ge $out.Count) { $final += $newKeys }
    foreach ($e in $toAdd) {
        if ($e.Sep) { $final += "$($e.Sep)#-#-#-" }
        $final += $e.Line
    }
    Write-Config $final
    Set-Status "✅ Imported $($toAdd.Count) host(s) from $path$(if ($newKeys.Count) { "; added $($newKeys.Count) key(s) to the key list" }). REVERT undoes it." Green
}

# --- Self-update: only for the standard install, %USERPROFILE%\ssh.ps1 ---
# Checked at start-up at most once a day (5 second timeout), or straight away
# with "update". A copy run from anywhere else is never checked or replaced.
$UpdateUrl = "https://raw.githubusercontent.com/markcross/windows-ssh/main/ssh.ps1"
$ReadmeUrl = "https://raw.githubusercontent.com/markcross/windows-ssh/main/README.md"
$UpdateCheckFile = "$ConfigFile.update-check"
$StandardScriptPath = "$env:USERPROFILE\ssh.ps1"

function Test-StandardInstall {
    return ($PSCommandPath -and $PSCommandPath -eq $StandardScriptPath)
}

# "0.29" -> 29, "1.2" -> 10002, for comparing.
function ConvertTo-VersionNumber {
    param($v)
    if ("$v" -match '^(\d+)\.(\d+)$') { return ([int]$Matches[1] * 10000 + [int]$Matches[2]) }
    return -1
}

# A unique ?nocache=... on each download: GitHub ignores it, but browser and
# corporate proxy caches treat it as a new address, so they can't hand back an
# old copy of the file.
function Get-NoCacheUrl {
    param($url)
    return "$($url)?nocache=$(Get-Date -Format 'yyyyMMddHHmmss')"
}

# Downloads the current ssh.ps1 from GitHub to a temporary file and checks it.
# Returns @{ Newer; File } if it's a newer version, @{ Latest } if not, or
# @{ Error } if it couldn't be fetched or doesn't look like this script.
function Get-NewerScript {
    param($TimeoutSec)
    $tmp = "$StandardScriptPath.download"
    try {
        Invoke-WebRequest -UseBasicParsing -TimeoutSec $TimeoutSec -Uri (Get-NoCacheUrl $UpdateUrl) -OutFile $tmp -ErrorAction Stop
    } catch {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        return @{ Error = $_.Exception.Message }
    }
    $text = Get-Content -LiteralPath $tmp -Raw
    $remote = ""
    if ($text -match '(?m)^\$Version = "(\d+\.\d+)"') { $remote = $Matches[1] }
    if (-not $remote -or $text -notmatch 'windows-ssh Quick Connect Menu' -or $text.Length -lt 20000) {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        return @{ Error = "the downloaded file doesn't look like ssh.ps1" }
    }
    if ((ConvertTo-VersionNumber $remote) -le (ConvertTo-VersionNumber $Version)) {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        return @{ Latest = $remote }
    }
    return @{ Newer = $remote; File = $tmp }
}

# Offers a newer version if there is one. Returns $true if ssh.ps1 was
# replaced, so the caller can end and the user starts the new version.
function Invoke-UpdateCheck {
    param([switch]$Manual)
    if (-not (Test-StandardInstall)) {
        if ($Manual) { Set-Status "Updates are only offered for the standard install, $StandardScriptPath. This copy is $PSCommandPath." DarkGray }
        return $false
    }
    if (-not $Manual) {
        # Once a day. Recorded before checking, so a slow or blocked network
        # costs at most one short wait per day.
        $today = Get-Today
        $last = ""
        if (Test-Path -LiteralPath $UpdateCheckFile) { $last = "$(Get-Content -LiteralPath $UpdateCheckFile -TotalCount 1)".Trim() }
        if ($last -eq $today) { return $false }
        Set-Content -LiteralPath $UpdateCheckFile -Value $today
    }

    $timeout = 5
    if ($Manual) {
        $timeout = 20
        Write-Host "`n🔄 Checking GitHub for a newer version..." -ForegroundColor Cyan
    }
    $found = Get-NewerScript $timeout
    if ($found.Error) {
        if ($Manual) { Set-Status "❌ Couldn't check for updates: $($found.Error)" Red }
        return $false
    }
    if (-not $found.Newer) {
        if ($Manual) { Set-Status "✅ You have the latest version (v$Version)." Green }
        return $false
    }

    Write-Host "`n🆕 windows-ssh v$($found.Newer) is available (you have v$Version)." -ForegroundColor Green
    Write-Host "   What's new: https://github.com/markcross/windows-ssh/pulls?q=is%3Apr+is%3Amerged" -ForegroundColor DarkGray
    Write-Host "   Your ssh-config-menu, backups and scp history aren't touched." -ForegroundColor DarkGray
    if (-not (Confirm-YesNo "Update now? (y/N)")) {
        Remove-Item -LiteralPath $found.File -Force -ErrorAction SilentlyContinue
        Set-Status "Update to v$($found.Newer) skipped. Type update to get it later." DarkGray
        return $false
    }
    try {
        Copy-Item -LiteralPath $StandardScriptPath -Destination "$StandardScriptPath.previous" -Force -ErrorAction Stop
        Move-Item -LiteralPath $found.File -Destination $StandardScriptPath -Force -ErrorAction Stop
        Unblock-File -LiteralPath $StandardScriptPath -ErrorAction SilentlyContinue
    } catch {
        Remove-Item -LiteralPath $found.File -Force -ErrorAction SilentlyContinue
        Set-Status "❌ Update failed: $($_.Exception.Message). Your current version is unchanged." Red
        return $false
    }
    Write-Host "`n✅ Updated to v$($found.Newer). The previous version is saved as ssh.ps1.previous." -ForegroundColor Green
    Show-LatestReadme | Out-Null
    Write-Host "`n   Start the menu again to use it:  .\ssh.ps1"
    return $true
}

# After an update: fetch the README to the temp folder and open it in
# Notepad, in its own window. (Paging it in the console didn't show: and this
# code runs from the version being updated *from*, so keep it simple.)
function Show-LatestReadme {
    $readme = "$env:TEMP\windows-ssh-README.md"
    try {
        Invoke-WebRequest -UseBasicParsing -TimeoutSec 20 -Uri (Get-NoCacheUrl $ReadmeUrl) -OutFile $readme -ErrorAction Stop
    } catch {
        Write-Host "   (Couldn't download the README: $($_.Exception.Message))" -ForegroundColor Yellow
        return
    }
    Write-Host "`n📖 The latest README follows (saved as $readme)." -ForegroundColor Cyan
    Start-Process notepad.exe -ArgumentList "`"$readme`""
}

# --- Main menu loop ---
if (Invoke-UpdateCheck) { return }   # updated: the user starts the new version
Show-MLDSANoticeOnce
do {
    Clear-Host
    Read-Config   # picks up changes from the key window or Notepad
    $menuItems = Build-MenuItems $hosts $sshDir
    $hostCount = $menuItems.Count
    $configIndex = $hostCount  # Configure comes straight after the hosts (x exits)

    Write-Host "`n📡 windows-ssh Quick Connect Menu v$Version" -ForegroundColor Cyan
    if ($menuItems.Count -eq 0) {
        Write-Host "⚠️ No host entries found in $ConfigFile" -ForegroundColor Yellow
        Write-Host "   Expected lines like: Alias#Host#Username#Keyname[#Folder]  (0+ adds one)" -ForegroundColor Yellow
    }
    # Build the entry lines first, so separator lines can be drawn as wide as
    # the longest entry.
    $lines = @()
    $width = 0
    for ($i = 0; $i -lt $menuItems.Count; $i++) {
        $entry = $menuItems[$i]
        $target = "{0}@{1}" -f $entry.Username, $entry.Host
        if ($entry.Folder) { $target += ":" + $entry.Folder }
        $line = "[{0}] {1} ({2}) [key: {3}]" -f $i, $target, $entry.Alias, $entry.Keyname
        $via = @()
        if ($entry.Port) { $via += "port $($entry.Port)" }
        if ($entry.Jump) { $via += "via $($entry.Jump)" }
        if ($via.Count -gt 0) { $line += " [$($via -join ', ')]" }
        if ($entry.Problem) { $line += "  ⚠️ $($entry.Problem): fix with $($i)e" }
        $lines += $line
        if (-not $entry.IsSeparator -and $line.Length -gt $width) { $width = $line.Length }
    }
    if ($width -lt 40) { $width = 40 }
    for ($i = 0; $i -lt $menuItems.Count; $i++) {
        $entry = $menuItems[$i]
        if ($entry.IsSeparator) {
            # "-----" alone is all dashes; "----- Production" keeps its label.
            $label = $entry.Alias.Trim()
            $sep = "[$i] "
            if ($label -match '[^-]') { $sep += "$label " }
            $pad = $width - $sep.Length
            if ($pad -gt 0) { $sep += ("-" * $pad) }
            Write-Host $sep -ForegroundColor DarkGray
        } else {
            Write-Host $lines[$i]
        }
    }
    Write-Host ("[{0}] Configure SSH Menu (edit config file)" -f $configIndex)
    Write-Host "`nAfter a number:  e edit   + insert above   - insert below   d delete" -ForegroundColor DarkGray
    Write-Host "                  < up   > down   , top   . bottom" -ForegroundColor DarkGray
    Write-Host "                  c copy from host   p push to host   i install a key on this host   kc check this host" -ForegroundColor DarkGray
    Write-Host "On its own:       x exit   REVERT undo last change   update   export   import" -ForegroundColor DarkGray
    Write-Host "                  ka add key   kl list keys   kw key watch   kc check servers" -ForegroundColor DarkGray
    if ($StatusText) {
        Write-Host "`n$StatusText" -ForegroundColor $StatusColor
        Set-Status ""
    }

    $action = ""
    do {
        $choiceRaw = (Read-Host "`nEnter the number of your choice").Trim()
        $isValid = $false
        if ($choiceRaw -match '^x$') {
            $action = "exit"
            $isValid = $true
        }
        elseif ($choiceRaw -match '^import$') {
            $action = "import"
            $isValid = $true
        }
        elseif ($choiceRaw -match '^export$') {
            $action = "export"
            $isValid = $true
        }
        elseif ($choiceRaw -match '^update$') {
            $action = "update"
            $isValid = $true
        }
        elseif ($choiceRaw -match '^(ka|kl|kw|kc)$') {
            $action = $choiceRaw.ToLower()
            $isValid = $true
        }
        elseif ($choiceRaw -match '^revert$') {
            $action = "revert"
            $isValid = $true
        }
        elseif ($choiceRaw -match '^(\d+)(kc|[e+\-<>,.dicp])$') {
            $action = $Matches[2].ToLower()
            # <n>kc gets its own name: plain "kc" (all servers) is handled
            # before the per-entry actions and would otherwise catch it.
            if ($action -eq "kc") { $action = "kc-one" }
            $choiceRaw = $Matches[1]
            $n = [int]$choiceRaw
            if ($menuItems.Count -eq 0) {
                $isValid = $n -eq 0 -and ($action -eq "+" -or $action -eq "-")
                if (-not $isValid) { Write-Host "❌ There are no entries yet: type 0+ to add one." }
            } else {
                $isValid = $n -lt $hostCount
                if (-not $isValid) { Write-Host "❌ That only works on host entries: 0 to $($hostCount - 1)." }
            }
        }
        else {
            $action = "connect"
            $isValid = $choiceRaw -match '^\d+$' -and [int]$choiceRaw -ge 0 -and [int]$choiceRaw -le $configIndex
            if (-not $isValid) {
                Write-Host "❌ Invalid choice. Enter a number between 0 and $configIndex, x to exit, or e.g. 0e to edit."
            }
        }
    } while (-not $isValid)

    if ($action -eq "exit") {
        Write-Host "`n👋 Exiting."
        break
    }

    if ($action -eq "import") {
        try { Invoke-Import } catch { Set-Status "❌ Import failed: $($_.Exception.Message)" Red }
        continue
    }

    if ($action -eq "export") {
        try { Invoke-Export } catch { Set-Status "❌ Export failed: $($_.Exception.Message)" Red }
        continue
    }

    if ($action -eq "update") {
        if (Invoke-UpdateCheck -Manual) { break }   # updated: start the new version
        continue
    }

    if ($action -eq "kl") {
        Start-Process powershell.exe -ArgumentList "-File", "`"$PSCommandPath`"", "keys"
        Set-Status "🔑 Key list opened in a new window." DarkGray
        continue
    }
    if ($action -eq "kc") {
        try { Show-ServerCheck } catch { Set-Status "❌ $($_.Exception.Message)" Red }
        continue
    }
    if ($action -eq "kw") {
        try { Show-KeyWatch } catch { Set-Status "❌ $($_.Exception.Message)" Red }
        continue
    }
    if ($action -eq "ka") {
        try { New-KeyPair } catch { Set-Status "❌ $($_.Exception.Message)" Red }
        continue
    }

    if ($action -ne "connect") {
        $entry = $null
        if ($action -ne "revert") {
            $choice = [int]$choiceRaw
            if ($menuItems.Count -gt 0) { $entry = $menuItems[$choice] }
        }
        if ($entry -and $entry.IsSeparator -and ($action -eq "c" -or $action -eq "p" -or $action -eq "i" -or $action -eq "kc-one")) {
            Set-Status "[$choice] is a separator line, not a host." DarkGray
            continue
        }
        if ($entry -and $entry.Problem -and ($action -eq "c" -or $action -eq "p" -or $action -eq "i" -or $action -eq "kc-one")) {
            Set-Status "❌ [$choice]: $($entry.Problem). Fix it with $($choice)e." Red
            continue
        }
        try {
            switch ($action) {
                "revert" { Restore-Config }
                "e"      { Edit-Entry $choice $entry }
                "+"      { Insert-Entry $choice $entry }
                "-"      { Insert-Entry $choice $entry -Below }
                "d"      { Remove-Entry $choice $entry }
                "i"      { Install-ChosenKeyOnHost $choice $entry }
                "c"      { Copy-FromHost $choice $entry }
                "p"      { Send-ToHost $choice $entry }
                "kc-one" { Show-OneServerCheck $choice $entry }
                "<"      { Move-Entry $choice ($choice - 1) }
                ">"      { Move-Entry $choice ($choice + 1) }
                ","      { Move-Entry $choice 0 }
                "."      { Move-Entry $choice ($hosts.Count - 1) }
            }
        } catch {
            Set-Status "❌ $($_.Exception.Message)" Red
        }
        continue
    }

    $choice = [int]$choiceRaw

    if ($choice -eq $configIndex) {
        Write-Host "`n📝 Opening config file in Notepad: $ConfigFile"
        Start-Process notepad.exe $ConfigFile
        break
    }

    $selected = $menuItems[$choice]
    if ($selected.IsSeparator) {
        Set-Status "[$choice] is a separator line, not a host." DarkGray
        continue
    }
    if ($selected.Problem) {
        Set-Status "❌ [$choice]: $($selected.Problem). Fix it with $($choice)e." Red
        continue
    }
    try {
        $extraText = (@(Get-SshExtraArgs $selected) -join ' ')
    } catch {
        Set-Status "❌ [$choice]: $($_.Exception.Message). Fix it with $($choice)e." Red
        continue
    }
    if ($extraText) { $extraText = " $extraText" }
    $viaText = ""
    if ($selected.Port) { $viaText += " on port $($selected.Port)" }
    if ($selected.Jump) { $viaText += " via $($selected.Jump)" }
    $keyPath = $selected.KeyPath
    $user = $selected.Username
    $targetHost = $selected.Host

    $folder = $selected.Folder

    if ($folder) {
        # -t forces an interactive terminal. Start the user's normal login shell,
        # and cd via bash's PROMPT_COMMAND, which runs just before the first prompt:
        # after .bash_profile, so a 'cd' in the profile can't undo it, and aliases
        # defined there still work. It removes itself after running once.
        # '' is an escaped single quote; `$SHELL is expanded by the server, not PowerShell.
        $sshCmd = "ssh -t -i `"$keyPath`"$extraText $user@$targetHost 'export PROMPT_COMMAND=''cd $folder; unset PROMPT_COMMAND''; exec `$SHELL -l'"
        $connectMsg = "🚀 Opened a new window connecting to $user@$targetHost$viaText and changing to $folder"
    } else {
        $sshCmd = "ssh -i `"$keyPath`"$extraText $user@$targetHost"
        $connectMsg = "🚀 Opened a new window connecting to $user@$targetHost$viaText"
    }

    Start-Process powershell.exe -ArgumentList "-NoExit", "-Command", $sshCmd
	# Start-Process wt.exe -ArgumentList "new-tab", "powershell", "-NoExit", "-Command", $sshCmd  # Didn't work to spawn to a tab instead of new window
    
    # No pause: the menu redraws straight away with the command shown under it,
    # ready for the next choice.
    Set-Status "$connectMsg`nRunning: $sshCmd" Cyan
} while ($true)

# I'm currently using Windows Terminal to front WSL 2 Ubuntu. I use it to SSH out to multiple servers.
# I'm now at a point where I'd need to run similar \ identical tasks across multiple servers,
# so I'd like to be able to say Open a new pane and SSH to server Foo, Bar and FooBar.
# I've got the server config stored in .ssh/config and SSH key access sorted.
# 
# https://stackoverflow.com/questions/67381475/windows-terminal-script-opening-panes-and-sshing-to-servers