#!/usr/bin/env pwsh
#
# Millennium Migration Utility
# PowerShell 7+ | Linux
#
# Usage:
#   millegrate -b
#   millegrate --backup
#   millegrate -r
#   millegrate --restore
#   millegrate -r /path/to/backup
#   millegrate -r --force
#
# Restore merges backed-up files into the current installation.
# It never removes unrelated plugins, themes, or files.

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Version = '0.0.1'
$HomeDirectory = $HOME
$BackupRoot = Join-Path $HomeDirectory '.config/millennium-migrate'
$PluginRoot = Join-Path $HomeDirectory '.local/share/millennium/plugins'
$ConfigRoot = Join-Path $HomeDirectory '.config/millennium'

function Write-Info([string] $Message) {
    Write-Host '[INFO] ' -ForegroundColor Cyan -NoNewline
    Write-Host $Message
}
function Write-Warn([string] $Message) {
    Write-Host '[WARN] ' -ForegroundColor Yellow -NoNewline
    Write-Host $Message
}
function Write-ErrorMessage([string] $Message) {
    Write-Host '[FAIL] ' -ForegroundColor Red -NoNewline
    Write-Host $Message
}
function Write-Ok([string] $Message) {
    Write-Host '[ OK ] ' -ForegroundColor Green -NoNewline
    Write-Host $Message
}

function Get-PropertyValue {
    param(
        [AllowNull()] [object] $Object,
        [Parameter(Mandatory)] [string] $Name,
        [AllowNull()] [object] $Default = $null
    )

    if ($null -eq $Object) { return $Default }

    $property = $Object.PSObject.Properties[$Name]
    if ($null -eq $property) { return $Default }

    return $property.Value
}

function Get-SteamRoot {
    $candidates = @(
        (Join-Path $HomeDirectory '.steam/steam'),
        (Join-Path $HomeDirectory '.local/share/Steam')
    )

    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Container) {
            return (Get-Item -LiteralPath $candidate -Force).FullName
        }
    }

    throw "Could not find a Steam installation. Checked: $($candidates -join ', ')"
}

function Get-DirectorySize([string] $Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return [int64]0 }

    $files = @(Get-ChildItem -LiteralPath $Path -File -Recurse -Force -ErrorAction SilentlyContinue)
    if ($files.Count -eq 0) { return [int64]0 }

    $sum = ($files | Measure-Object -Property Length -Sum).Sum
    if ($null -eq $sum) { return [int64]0 }
    return [int64]$sum
}

function Format-Size([int64] $Bytes) {
    if ($Bytes -ge 1GB) { return '{0:N2} GB' -f ($Bytes / 1GB) }
    if ($Bytes -ge 1MB) { return '{0:N2} MB' -f ($Bytes / 1MB) }
    if ($Bytes -ge 1KB) { return '{0:N2} KB' -f ($Bytes / 1KB) }
    return "$Bytes bytes"
}

function Copy-DirectoryContents {
    param(
        [Parameter(Mandatory)] [string] $Source,
        [Parameter(Mandatory)] [string] $Destination
    )

    if (-not (Test-Path -LiteralPath $Source -PathType Container)) {
        throw "Source directory does not exist: $Source"
    }

    New-Item -ItemType Directory -Path $Destination -Force | Out-Null

    # Enumerating with -Force also includes hidden files and directories.
    foreach ($item in Get-ChildItem -LiteralPath $Source -Force) {
        Copy-Item -LiteralPath $item.FullName -Destination $Destination -Recurse -Force
    }
}

function Get-InstalledPluginIds {
    if (-not (Test-Path -LiteralPath $PluginRoot -PathType Container)) {
        return @()
    }

    return @(
        Get-ChildItem -LiteralPath $PluginRoot -Directory -Force |
            Select-Object -ExpandProperty Name |
            Sort-Object
    )
}

function Get-EnabledPluginIds([string] $ConfigFile) {
    if (-not (Test-Path -LiteralPath $ConfigFile -PathType Leaf)) { return @() }

    try {
        $config = Get-Content -LiteralPath $ConfigFile -Raw | ConvertFrom-Json
        $plugins = Get-PropertyValue -Object $config -Name 'plugins'
        $enabled = Get-PropertyValue -Object $plugins -Name 'enabledPlugins' -Default @()
        return @($enabled | Where-Object { $_ -is [string] -and $_.Length -gt 0 })
    }
    catch {
        Write-Warn "Could not read enabled plugin IDs from config.json: $($_.Exception.Message)"
        return @()
    }
}

function Get-ThemeInstallations([string] $SteamRoot) {
    $themeRoots = @(
        [pscustomobject]@{
            Kind = 'millennium'
            Path = (Join-Path $SteamRoot 'millennium/themes')
            RelativeRoot = 'millennium/themes'
        },
        [pscustomobject]@{
            Kind = 'legacy'
            Path = (Join-Path $SteamRoot 'steamui/skins')
            RelativeRoot = 'steamui/skins'
        }
    )

    $found = @()

    foreach ($root in $themeRoots) {
        if (-not (Test-Path -LiteralPath $root.Path -PathType Container)) { continue }

        foreach ($directory in Get-ChildItem -LiteralPath $root.Path -Directory -Force) {
            $skinFile = Join-Path $directory.FullName 'skin.json'
            $metadataFile = Join-Path $directory.FullName 'metadata.json'

            # A directory is considered a theme only when it has theme metadata.
            # This avoids treating arbitrary/default folders as installed themes.
            if (-not (Test-Path -LiteralPath $skinFile -PathType Leaf) -and
                -not (Test-Path -LiteralPath $metadataFile -PathType Leaf)) {
                continue
            }

            $metadata = $null
            if (Test-Path -LiteralPath $metadataFile -PathType Leaf) {
                try {
                    $metadata = Get-Content -LiteralPath $metadataFile -Raw | ConvertFrom-Json
                }
                catch {
                    Write-Warn "Could not parse metadata.json for theme '$($directory.Name)'. The theme files will still be backed up."
                }
            }

            $found += [pscustomobject]@{
                Name = $directory.Name
                Kind = $root.Kind
                Path = $directory.FullName
                RelativePath = "$($root.RelativeRoot)/$($directory.Name)"
                Owner = [string](Get-PropertyValue -Object $metadata -Name 'owner' -Default '')
                Repo = [string](Get-PropertyValue -Object $metadata -Name 'repo' -Default '')
                Commit = [string](Get-PropertyValue -Object $metadata -Name 'commit' -Default '')
            }
        }
    }

    return @($found)
}

function Invoke-Backup {
    $steamRoot = Get-SteamRoot
    $configFile = Join-Path $ConfigRoot 'config.json'
    $quickCssFile = Join-Path $ConfigRoot 'quick.css'

    Write-Host ''
    Write-Host 'Millennium Migration Utility' -ForegroundColor White
    Write-Host 'BACKUP' -ForegroundColor White
    Write-Host ''

    Write-Info "Steam:   $steamRoot"
    Write-Info "Plugins: $PluginRoot"
    Write-Info "Config:  $ConfigRoot"
    Write-Info "Backup:  $BackupRoot"

    $pluginIds = @(Get-InstalledPluginIds)
    $enabledPluginIds = @(Get-EnabledPluginIds -ConfigFile $configFile)
    $themes = @(Get-ThemeInstallations -SteamRoot $steamRoot)

    $activeTheme = ''
    if (Test-Path -LiteralPath $configFile -PathType Leaf) {
        try {
            $config = Get-Content -LiteralPath $configFile -Raw | ConvertFrom-Json
            $themeSettings = Get-PropertyValue -Object $config -Name 'themes'
            $activeTheme = [string](Get-PropertyValue -Object $themeSettings -Name 'activeTheme' -Default '')
        }
        catch {
            Write-Warn "Could not determine the active theme from config.json."
        }
    }

    Write-Host ''
    Write-Info "Found $($pluginIds.Count) installed plugins and $($themes.Count) theme directories."
    if ($enabledPluginIds.Count -gt 0) {
        Write-Info "$($enabledPluginIds.Count) enabled plugin IDs recorded in config.json."
    }
    if ($activeTheme) {
        Write-Info "Active theme: $activeTheme"
    }

    $timestamp = Get-Date -Format 'yyyy-MM-dd-HH-mm-ss'
    New-Item -ItemType Directory -Path $BackupRoot -Force | Out-Null
    $finalPath = Join-Path $BackupRoot "backup-$timestamp"
    if (Test-Path -LiteralPath $finalPath) {
        $finalPath = Join-Path $BackupRoot ("backup-{0}-{1}" -f $timestamp, ([guid]::NewGuid().ToString('N').Substring(0, 6)))
    }

    $stagingPath = "$finalPath.partial"
    if (Test-Path -LiteralPath $stagingPath) {
        Remove-Item -LiteralPath $stagingPath -Recurse -Force
    }

    try {
        $payload = Join-Path $stagingPath 'payload'
        New-Item -ItemType Directory -Path $payload -Force | Out-Null

        if (Test-Path -LiteralPath $PluginRoot -PathType Container) {
            Write-Info 'Copying plugins...'
            Copy-DirectoryContents -Source $PluginRoot -Destination (Join-Path $payload 'plugins')
        }
        else {
            Write-Warn 'Plugin directory not found; no plugin files will be included.'
        }

        $themeManifest = @()
        foreach ($theme in $themes) {
            Write-Info "Copying theme: $($theme.Name)..."
            $themeDestination = Join-Path (Join-Path $payload 'themes') $theme.Kind
            New-Item -ItemType Directory -Path $themeDestination -Force | Out-Null
            Copy-Item -LiteralPath $theme.Path -Destination $themeDestination -Recurse -Force

            $themeManifest += [pscustomobject]@{
                name = $theme.Name
                source = $theme.RelativePath
                kind = $theme.Kind
                owner = $theme.Owner
                repo = $theme.Repo
                commit = $theme.Commit
                active = ($theme.Name -eq $activeTheme)
            }
        }

        $configFiles = @()
        if (Test-Path -LiteralPath $ConfigRoot -PathType Container) {
            Write-Info 'Copying Millennium configuration...'
            $configDestination = Join-Path $payload 'config'
            New-Item -ItemType Directory -Path $configDestination -Force | Out-Null

            foreach ($fileName in @('config.json', 'quick.css')) {
                $sourceFile = Join-Path $ConfigRoot $fileName
                if (Test-Path -LiteralPath $sourceFile -PathType Leaf) {
                    Copy-Item -LiteralPath $sourceFile -Destination $configDestination -Force
                    $configFiles += $fileName
                }
            }
        }
        else {
            Write-Warn 'Millennium configuration directory not found.'
        }

        $manifest = [ordered]@{
            formatVersion = 2
            utilityVersion = $Version
            createdAt = (Get-Date).ToString('o')
            steamRootAtBackup = $steamRoot
            pluginDirectory = '.local/share/millennium/plugins'
            installedPlugins = @($pluginIds)
            enabledPlugins = @($enabledPluginIds)
            themes = @($themeManifest)
            configFiles = @($configFiles)
            activeTheme = $activeTheme
        }

        $manifestPath = Join-Path $stagingPath 'manifest.json'
        $manifest | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $manifestPath -Encoding utf8

        $size = Get-DirectorySize -Path $stagingPath
        Move-Item -LiteralPath $stagingPath -Destination $finalPath

        Write-Host ''
        Write-Ok 'Backup completed successfully!'
        Write-Host ''
        Write-Host "  Location: $finalPath"
        Write-Host "  Plugins:  $($pluginIds.Count) installed ($($enabledPluginIds.Count) enabled)"
        Write-Host "  Themes:   $($themeManifest.Count)"
        Write-Host "  Config:   $($configFiles -join ', ')"
        Write-Host "  Size:     $(Format-Size $size)"

        if ($themeManifest.Count -gt 0) {
            Write-Host ''
            Write-Host 'Themes:'
            foreach ($theme in $themeManifest) {
                $suffix = if ($theme.active) { ' (active)' } else { '' }
                Write-Host "  - $($theme.name)$suffix"
            }
        }
        Write-Host ''
    }
    catch {
        if (Test-Path -LiteralPath $stagingPath) {
            Remove-Item -LiteralPath $stagingPath -Recurse -Force -ErrorAction SilentlyContinue
        }
        throw
    }
}

function Resolve-BackupPath([string] $RequestedPath) {
    if ($RequestedPath) {
        $candidate = [System.IO.Path]::GetFullPath($RequestedPath)
        if (-not (Test-Path -LiteralPath $candidate -PathType Container)) {
            throw "Backup directory does not exist: $RequestedPath"
        }
        if (-not (Test-Path -LiteralPath (Join-Path $candidate 'manifest.json') -PathType Leaf)) {
            throw "That directory does not contain a manifest.json: $RequestedPath"
        }
        return $candidate
    }

    if (-not (Test-Path -LiteralPath $BackupRoot -PathType Container)) {
        throw "No backup directory exists at $BackupRoot"
    }

    $latest = Get-ChildItem -LiteralPath $BackupRoot -Directory -Force |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'manifest.json') } |
        Sort-Object -Property LastWriteTime -Descending |
        Select-Object -First 1

    if ($null -eq $latest) {
        throw "No valid backups were found in $BackupRoot"
    }

    return $latest.FullName
}

function Copy-BackedUpTheme {
    param(
        [Parameter(Mandatory)] [string] $BackupPayload,
        [Parameter(Mandatory)] [object] $Theme,
        [Parameter(Mandatory)] [string] $SteamRoot
    )

    $kind = [string](Get-PropertyValue -Object $Theme -Name 'kind' -Default '')
    $name = [string](Get-PropertyValue -Object $Theme -Name 'name' -Default '')
    $relativeSource = [string](Get-PropertyValue -Object $Theme -Name 'source' -Default '')

    if ($kind -notin @('millennium', 'legacy') -or [string]::IsNullOrWhiteSpace($name)) {
        throw 'The backup manifest contains an invalid theme entry.'
    }

    # Only accept the expected relative roots; this prevents path traversal
    # from a malformed or manually edited manifest.
    $expectedPrefix = if ($kind -eq 'millennium') { 'millennium/themes/' } else { 'steamui/skins/' }
    if (-not $relativeSource.StartsWith($expectedPrefix, [StringComparison]::Ordinal) -or
        $relativeSource.Contains('..') -or
        [System.IO.Path]::IsPathRooted($relativeSource)) {
        throw "Unsafe theme destination in manifest: $relativeSource"
    }

    $sourceDirectory = Join-Path (Join-Path (Join-Path $BackupPayload 'themes') $kind) $name
    if (-not (Test-Path -LiteralPath $sourceDirectory -PathType Container)) {
        throw "Backed-up theme files are missing: $sourceDirectory"
    }

    $destinationDirectory = Join-Path $SteamRoot ($relativeSource -replace '/', [System.IO.Path]::DirectorySeparatorChar)
    Copy-DirectoryContents -Source $sourceDirectory -Destination $destinationDirectory
}

function Invoke-Restore {
    param(
        [string] $RequestedPath,
        [bool] $Force
    )

    $backupPath = Resolve-BackupPath -RequestedPath $RequestedPath
    $manifestPath = Join-Path $backupPath 'manifest.json'
    $payload = Join-Path $backupPath 'payload'

    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    $formatVersion = [int](Get-PropertyValue -Object $manifest -Name 'formatVersion' -Default 0)
    if ($formatVersion -ne 2) {
        throw "Unsupported backup format version '$formatVersion'. This script restores v2 backups."
    }
    if (-not (Test-Path -LiteralPath $payload -PathType Container)) {
        throw "Backup payload is missing: $payload"
    }

    $steamRoot = Get-SteamRoot

    Write-Host ''
    Write-Host 'Millennium Migration Utility' -ForegroundColor White
    Write-Host 'RESTORE' -ForegroundColor White
    Write-Host ''
    Write-Info "Backup:  $backupPath"
    Write-Info "Steam:   $steamRoot"
    Write-Info "Plugins: $PluginRoot"
    Write-Info "Config:  $ConfigRoot"

    $plugins = @(Get-PropertyValue -Object $manifest -Name 'installedPlugins' -Default @())
    $themes = @(Get-PropertyValue -Object $manifest -Name 'themes' -Default @())
    $configFiles = @(Get-PropertyValue -Object $manifest -Name 'configFiles' -Default @())

    Write-Host ''
    Write-Host "  Plugins: $($plugins.Count)"
    Write-Host "  Themes:  $($themes.Count)"
    Write-Host "  Config:  $($configFiles -join ', ')"

    if (-not $Force) {
        Write-Host ''
        Write-Warn 'Existing files with matching names may be overwritten. Unrelated files will be kept.'
        $confirmation = Read-Host 'Continue with restore? [y/N]'
        if ($confirmation -notin @('y', 'Y', 'yes', 'YES', 'Yes')) {
            Write-Warn 'Restore cancelled.'
            return
        }
    }

    $pluginPayload = Join-Path $payload 'plugins'
    if (Test-Path -LiteralPath $pluginPayload -PathType Container) {
        Write-Info 'Restoring plugins...'
        Copy-DirectoryContents -Source $pluginPayload -Destination $PluginRoot
    }

    foreach ($theme in $themes) {
        $themeName = [string](Get-PropertyValue -Object $theme -Name 'name' -Default 'Unknown')
        Write-Info "Restoring theme: $themeName..."
        Copy-BackedUpTheme -BackupPayload $payload -Theme $theme -SteamRoot $steamRoot
    }

    $configPayload = Join-Path $payload 'config'
    if (Test-Path -LiteralPath $configPayload -PathType Container) {
        Write-Info 'Restoring Millennium configuration...'
        New-Item -ItemType Directory -Path $ConfigRoot -Force | Out-Null

        foreach ($fileName in $configFiles) {
            if ($fileName -notin @('config.json', 'quick.css')) {
                Write-Warn "Ignoring unexpected config file entry: $fileName"
                continue
            }

            $sourceFile = Join-Path $configPayload $fileName
            if (Test-Path -LiteralPath $sourceFile -PathType Leaf) {
                Copy-Item -LiteralPath $sourceFile -Destination $ConfigRoot -Force
            }
        }
    }

    Write-Host ''
    Write-Ok 'Restore completed successfully!'
    Write-Host ''
    Write-Host '  Existing unrelated plugins, themes, and files were left untouched.'
    Write-Host '  Restart Steam for Millennium to reload the restored configuration.'
    Write-Host ''
}

function Show-Usage {
    Write-Host @"
Millennium Migration Utility v$Version

Usage:
  millegrate -b                      Create a backup
  millegrate -r [backup-path]         Restore the latest backup, or a specified one
  millegrate -r [backup-path] --force Restore without confirmation
  millegrate --help                   Show this help

Options:
  -b, --backup    Back up plugins, themes, and Millennium configuration
  -r, --restore   Restore a backup (latest backup is selected by default)
  --force         Skip restore confirmation
  -h, --help      Show this help

Default backup directory:
  $BackupRoot
"@
}

try {
    if (-not $IsLinux) {
        throw 'This script is intended for Linux.'
    }

    $mode = ''
    $force = $false
    $requestedPath = ''

    foreach ($argument in $args) {
        switch -Regex ($argument) {
            '^(--help|-h)$' {
                Show-Usage
                exit 0
            }
            '^(--backup|-b)$' {
                if ($mode -and $mode -ne 'backup') { throw 'Choose either backup or restore, not both.' }
                $mode = 'backup'
                continue
            }
            '^(--restore|-r)$' {
                if ($mode -and $mode -ne 'restore') { throw 'Choose either backup or restore, not both.' }
                $mode = 'restore'
                continue
            }
            '^--force$' {
                $force = $true
                continue
            }
            default {
                if ($argument.StartsWith('-')) {
                    throw "Unknown option: $argument"
                }
                if ($requestedPath) {
                    throw 'Only one backup path may be specified.'
                }
                $requestedPath = $argument
            }
        }
    }

    if (-not $mode) {
        Show-Usage
        exit 1
    }

    if ($mode -eq 'backup') {
        if ($requestedPath) { throw 'A custom backup path is only valid with --restore.' }
        if ($force) { throw '--force is only valid with --restore.' }
        Invoke-Backup
    }
    else {
        Invoke-Restore -RequestedPath $requestedPath -Force $force
    }
}
catch {
    Write-Host ''
    Write-ErrorMessage $_.Exception.Message
    Write-Host ''
    exit 1
}
