param(
    [string]$ForeverPath,
    [switch]$Preview
)

$ErrorActionPreference = 'Stop'
if (-not $ForeverPath) {
    $ForeverPath = Join-Path $PSScriptRoot '../../..'
}
$ForeverPath = (Resolve-Path -LiteralPath $ForeverPath).Path
$trackerToc = Join-Path $ForeverPath 'Interface/AddOns/DevsQuestTracker/DevsQuestTracker_Forever.toc'
$accounts = Join-Path $ForeverPath 'WTF/Account'
if (-not (Test-Path -LiteralPath $trackerToc -PathType Leaf)) {
    throw 'Run this from the installed DevsQuestTracker folder, or pass -ForeverPath with your _forever_ folder.'
}
if (-not (Test-Path -LiteralPath $accounts -PathType Container)) {
    Write-Output 'No previous settings found.'
    return
}
$running = Get-Process -Name Wow -ErrorAction SilentlyContinue | Where-Object {
    -not $_.Path -or $_.Path -eq (Join-Path $ForeverPath 'Wow.exe')
}
if (-not $Preview -and $running) {
    throw 'Exit World of Warcraft before importing settings.'
}

$utf8 = New-Object System.Text.UTF8Encoding($false, $true)
$header = [regex]'(?m)^([A-Za-z_][A-Za-z_0-9]*)[ \t]*=[ \t]*'

function Get-Assignments($Content, $File) {
    $assignments = @{}
    $headers = $header.Matches($Content)
    if (($headers.Count -eq 0 -and $Content.Trim()) -or
        ($headers.Count -gt 0 -and $Content.Substring(0, $headers[0].Index).Trim())) {
        throw "Unrecognized SavedVariables format in $File"
    }
    for ($i = 0; $i -lt $headers.Count; $i++) {
        $match = $headers[$i]
        $end = $Content.Length
        if ($i + 1 -lt $headers.Count) {
            $end = $headers[$i + 1].Index
        }
        $name = $match.Groups[1].Value
        $start = $match.Index + $match.Length
        $value = $Content.Substring($start, $end - $start).Trim()
        # WoW serializes top-level tables with the closing brace at column one.
        if ($assignments.ContainsKey($name) -or
            $value -cnotmatch '(?m)\A(?:\{[ \t]*\r?\n[\s\S]*?^\}[ \t]*|\{[ \t]*\}|nil|true|false)\z') {
            throw "Unrecognized value for $name in $File"
        }
        $assignments[$name] = $value
    }
    return $assignments
}

function Get-Import($Directory, $Sources) {
    $target = Join-Path $Directory 'DevsQuestTracker.lua'
    $original = ''
    if (Test-Path -LiteralPath $target -PathType Leaf) {
        $original = [IO.File]::ReadAllText($target, $utf8)
    }
    $existing = Get-Assignments $original $target
    $additions = @()
    foreach ($source in $Sources) {
        $path = Join-Path $Directory $source.File
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            continue
        }
        $saved = Get-Assignments ([IO.File]::ReadAllText($path, $utf8)) $path
        foreach ($name in $source.Keys.Keys) {
            $destination = $source.Keys[$name]
            if (-not $existing.ContainsKey($destination) -and $saved.ContainsKey($name) -and $saved[$name] -ne 'nil') {
                $additions += "$destination = $($saved[$name])"
            }
        }
    }
    if ($additions.Count -gt 0) {
        return @{ Path = $target; Original = $original; Additions = $additions }
    }
}

$accountSources = @(
    @{ File = 'Questie.lua'; Keys = @{ QuestieConfig = 'QuestieConfig'; QuestieProfilerEnabled = 'QuestieProfilerEnabled' } }
    @{ File = 'OpenMap.lua'; Keys = @{ OpenMapDB = 'DevsBetterMapDB' } }
)
$characterSources = @(
    @{ File = 'Questie.lua'; Keys = @{ QuestieConfigCharacter = 'QuestieConfigCharacter' } }
    @{ File = 'OpenMap.lua'; Keys = @{ OpenMapCharDB = 'DevsBetterMapCharDB' } }
)
$imports = @(
    foreach ($account in Get-ChildItem -LiteralPath $accounts -Directory) {
        Get-Import (Join-Path $account.FullName 'SavedVariables') $accountSources
        foreach ($realm in Get-ChildItem -LiteralPath $account.FullName -Directory) {
            foreach ($character in Get-ChildItem -LiteralPath $realm.FullName -Directory) {
                Get-Import (Join-Path $character.FullName 'SavedVariables') $characterSources
            }
        }
    }
)
foreach ($import in $imports) {
    if ($Preview) {
        Write-Output "Would import missing settings into $($import.Path)"
        continue
    }
    $temp = "$($import.Path).import-$([guid]::NewGuid()).tmp"
    try {
        $content = $import.Original + [Environment]::NewLine +
            ($import.Additions -join [Environment]::NewLine) + [Environment]::NewLine
        [IO.File]::WriteAllText($temp, $content, $utf8)
        if (Test-Path -LiteralPath $import.Path -PathType Leaf) {
            if ([IO.File]::ReadAllText($import.Path, $utf8) -cne $import.Original) {
                throw "Settings changed during import: $($import.Path)"
            }
            [IO.File]::Replace($temp, $import.Path, "$($import.Path).before-import-$([guid]::NewGuid()).bak")
        } else {
            [IO.File]::Move($temp, $import.Path)
        }
        Write-Output "Imported missing settings into $($import.Path)"
    } finally {
        if (Test-Path -LiteralPath $temp) {
            Remove-Item -LiteralPath $temp
        }
    }
}
if ($imports.Count -eq 0) {
    Write-Output 'No missing settings to import.'
}
