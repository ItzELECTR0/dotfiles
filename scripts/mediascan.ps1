[CmdletBinding()]
param(
    [string]$MusicPath = (Join-Path $HOME 'Media/Music'),
    [string]$OutputDirectory = (Join-Path $HOME 'Media/Music-Audit'),

    # A file is considered Hi-Res when it meets BOTH thresholds.
    [ValidateRange(1, 128)]
    [int]$HiResMinBitDepth = 24,

    [ValidateRange(1, 768000)]
    [int]$HiResMinSampleRate = 48000,

    # A less-universal tag is considered common if at least this share of
    # your library has it. Missing common tags are reported as metadata gaps.
    [ValidateRange(0.1, 1.0)]
    [double]$CommonTagThreshold = 0.80,

    [string[]]$RequiredTags = @('title', 'artist', 'album'),
    [string[]]$RecommendedTags = @('albumartist', 'track', 'date', 'genre')
)

$ErrorActionPreference = 'Stop'

# Map common Vorbis-comment / ID3 / MP4 tag spellings to canonical names.
$TagAliases = @{
    title       = @('title')
    artist      = @('artist', 'artists')
    album       = @('album')
    albumartist = @('albumartist', 'album_artist', 'album artist', 'band')
    track       = @('track', 'tracknumber', 'track_number', 'track no')
    disc        = @('disc', 'discnumber', 'disk', 'disknumber', 'disc_number')
    date        = @('date', 'year', 'originaldate', 'releasedate')
    genre       = @('genre')
    tracktotal  = @('tracktotal', 'totaltracks', 'total_tracks', 'tracks')
    disctotal   = @('disctotal', 'totaldiscs', 'total_discs')
    composer    = @('composer')
    label       = @('label', 'publisher')
    copyright   = @('copyright')
    isrc        = @('isrc')
    bpm         = @('bpm', 'tempo')
    comment     = @('comment', 'description')
    lyricist    = @('lyricist', 'author')
    conductor   = @('conductor')
    sortartist  = @('artistsort', 'artist_sort', 'sortartist')
    sortalbumartist = @('albumartistsort', 'album_artist_sort', 'sortalbumartist')
}

$script:TagAliasLookup = @{}
foreach ($canonicalName in $TagAliases.Keys) {
    foreach ($aliasName in $TagAliases[$canonicalName]) {
        $normalizedAlias = ($aliasName.ToLowerInvariant() -replace '[^a-z0-9]', '')
        $script:TagAliasLookup[$normalizedAlias] = $canonicalName
    }
}

function Get-JsonValue {
    param(
        [AllowNull()][object]$Object,
        [Parameter(Mandatory)][string]$Name
    )

    if ($null -eq $Object) {
        return $null
    }

    if ($Object -is [System.Collections.IDictionary]) {
        foreach ($key in $Object.Keys) {
            if ([string]$key -ieq $Name) {
                return $Object[$key]
            }
        }
        return $null
    }

    $property = $Object.PSObject.Properties |
        Where-Object { $_.Name -ieq $Name } |
        Select-Object -First 1

    if ($null -ne $property) {
        return $property.Value
    }

    return $null
}

function ConvertTo-PositiveInt {
    param([AllowNull()][object]$Value)

    $parsed = 0
    if ([int]::TryParse([string]$Value, [ref]$parsed) -and $parsed -gt 0) {
        return $parsed
    }

    return $null
}

function Get-AudioTagMap {
    param(
        [AllowNull()][object]$FormatObject,
        [AllowNull()][object]$AudioStream
    )

    $tagMap = @{}
    $tagSources = [System.Collections.Generic.List[object]]::new()

    $formatTags = Get-JsonValue -Object $FormatObject -Name 'tags'
    $streamTags = Get-JsonValue -Object $AudioStream -Name 'tags'

    if ($null -ne $formatTags) { $tagSources.Add($formatTags) }
    if ($null -ne $streamTags) { $tagSources.Add($streamTags) }

    foreach ($source in $tagSources) {
        if ($source -isnot [System.Collections.IDictionary]) {
            continue
        }

        foreach ($entry in $source.GetEnumerator()) {
            $normalizedName = ([string]$entry.Key).ToLowerInvariant() -replace '[^a-z0-9]', ''

            if ($script:TagAliasLookup.ContainsKey($normalizedName)) {
                $canonicalName = $script:TagAliasLookup[$normalizedName]
                $value = [string]$entry.Value

                # Prefer the first non-empty value, normally the container-level tag.
                if (-not $tagMap.ContainsKey($canonicalName) -or
                    [string]::IsNullOrWhiteSpace([string]$tagMap[$canonicalName])) {
                    if (-not [string]::IsNullOrWhiteSpace($value)) {
                        $tagMap[$canonicalName] = $value.Trim()
                    }
                }
            }
        }
    }

    return $tagMap
}

function Get-FFprobeData {
    param(
        [Parameter(Mandatory)][string]$FFprobePath,
        [Parameter(Mandatory)][string]$FilePath
    )

    $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $FFprobePath
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.CreateNoWindow = $true

    # ArgumentList avoids quoting bugs with spaces, apostrophes, or special characters.
    foreach ($argument in @('-v', 'error', '-show_format', '-show_streams', '-of', 'json')) {
        $startInfo.ArgumentList.Add($argument)
    }
    $startInfo.ArgumentList.Add($FilePath)

    $process = [System.Diagnostics.Process]::new()
    try {
        $process.StartInfo = $startInfo
        if (-not $process.Start()) {
            throw 'Could not start ffprobe.'
        }

        # Drain both pipes concurrently so a verbose ffprobe error cannot fill
        # stderr's buffer and block the process while stdout is being read.
        $stdoutTask = $process.StandardOutput.ReadToEndAsync()
        $stderrTask = $process.StandardError.ReadToEndAsync()
        $process.WaitForExit()
        $standardOutput = $stdoutTask.GetAwaiter().GetResult()
        $standardError = $stderrTask.GetAwaiter().GetResult()

        if ($process.ExitCode -ne 0) {
            throw "ffprobe exited with code $($process.ExitCode): $standardError"
        }

        if ([string]::IsNullOrWhiteSpace($standardOutput)) {
            throw 'ffprobe returned no data.'
        }

        return ConvertFrom-Json -InputObject $standardOutput -AsHashtable
    }
    finally {
        $process.Dispose()
    }
}

if (-not (Test-Path -LiteralPath $MusicPath -PathType Container)) {
    throw "Music directory does not exist: $MusicPath"
}

$ffprobeCommand = Get-Command ffprobe -ErrorAction SilentlyContinue
if ($null -eq $ffprobeCommand) {
    throw 'ffprobe was not found. Install FFmpeg (which provides ffprobe) and make sure it is on PATH.'
}
$ffprobePath = if ($ffprobeCommand.Source) { $ffprobeCommand.Source } else { $ffprobeCommand.Path }

$audioExtensions = @(
    '.flac', '.wav', '.mp3', '.m4a', '.m4b', '.aac', '.ogg', '.oga', '.opus',
    '.ape', '.wv', '.wma', '.aif', '.aiff', '.mka', '.mpc', '.tta', '.tak'
)

Write-Host "Scanning: $MusicPath"
$files = @(
    Get-ChildItem -LiteralPath $MusicPath -File -Recurse -ErrorAction Stop |
        Where-Object { $audioExtensions -contains $_.Extension.ToLowerInvariant() }
)

if ($files.Count -eq 0) {
    Write-Warning "No supported audio files were found under: $MusicPath"
    return
}

$records = [System.Collections.Generic.List[object]]::new()

for ($index = 0; $index -lt $files.Count; $index++) {
    $file = $files[$index]
    $percent = [int](($index + 1) / $files.Count * 100)
    Write-Progress -Activity 'Auditing music library' `
        -Status "[$($index + 1)/$($files.Count)] $($file.Name)" `
        -PercentComplete $percent

    try {
        $probe = Get-FFprobeData -FFprobePath $ffprobePath -FilePath $file.FullName
        $streams = @(Get-JsonValue -Object $probe -Name 'streams')
        $audioStream = $streams |
            Where-Object { (Get-JsonValue -Object $_ -Name 'codec_type') -eq 'audio' } |
            Select-Object -First 1

        if ($null -eq $audioStream) {
            throw 'No audio stream was found.'
        }

        $formatObject = Get-JsonValue -Object $probe -Name 'format'
        $tags = Get-AudioTagMap -FormatObject $formatObject -AudioStream $audioStream

        $codec = [string](Get-JsonValue -Object $audioStream -Name 'codec_name')
        if ([string]::IsNullOrWhiteSpace($codec)) { $codec = 'unknown' }

        $sampleRate = ConvertTo-PositiveInt (Get-JsonValue -Object $audioStream -Name 'sample_rate')
        $bitDepth = ConvertTo-PositiveInt (Get-JsonValue -Object $audioStream -Name 'bits_per_raw_sample')
        if ($null -eq $bitDepth) {
            $bitDepth = ConvertTo-PositiveInt (Get-JsonValue -Object $audioStream -Name 'bits_per_sample')
        }
        $channels = ConvertTo-PositiveInt (Get-JsonValue -Object $audioStream -Name 'channels')

        $durationSeconds = $null
        $durationText = Get-JsonValue -Object $formatObject -Name 'duration'
        if ($null -eq $durationText) {
            $durationText = Get-JsonValue -Object $audioStream -Name 'duration'
        }
        $durationValue = 0.0
        if ([double]::TryParse(
            [string]$durationText,
            [System.Globalization.NumberStyles]::Float,
            [System.Globalization.CultureInfo]::InvariantCulture,
            [ref]$durationValue
        )) {
            $durationSeconds = [math]::Round($durationValue, 2)
        }

        if ($codec -ne 'flac') {
            $qualityStatus = 'Not FLAC'
        }
        elseif ($null -eq $sampleRate -or $null -eq $bitDepth) {
            $qualityStatus = 'Unknown technical properties'
        }
        elseif ($bitDepth -ge $HiResMinBitDepth -and $sampleRate -ge $HiResMinSampleRate) {
            $qualityStatus = 'Hi-Res FLAC'
        }
        elseif ($bitDepth -ge 16 -and $sampleRate -ge 44100) {
            $qualityStatus = 'Non-Hi-Res FLAC (CD quality or better)'
        }
        else {
            $qualityStatus = 'Below CD-quality FLAC'
        }

        $records.Add([pscustomobject]@{
            FilePath       = $file.FullName
            RelativePath   = [System.IO.Path]::GetRelativePath($MusicPath, $file.FullName)
            Extension      = $file.Extension.TrimStart('.').ToUpperInvariant()
            Codec          = $codec
            Container      = [string](Get-JsonValue -Object $formatObject -Name 'format_name')
            SampleRateHz   = $sampleRate
            BitDepth       = $bitDepth
            Channels       = $channels
            DurationSeconds = $durationSeconds
            QualityStatus  = $qualityStatus
            Tags           = $tags
            ProbeError     = $null
        })
    }
    catch {
        # Keep failed files in the report instead of silently skipping them.
        $records.Add([pscustomobject]@{
            FilePath        = $file.FullName
            RelativePath    = [System.IO.Path]::GetRelativePath($MusicPath, $file.FullName)
            Extension       = $file.Extension.TrimStart('.').ToUpperInvariant()
            Codec           = 'unknown'
            Container       = $null
            SampleRateHz    = $null
            BitDepth        = $null
            Channels        = $null
            DurationSeconds = $null
            QualityStatus   = 'Could not read file'
            Tags            = @{}
            ProbeError      = $_.Exception.Message
        })
    }
}

Write-Progress -Activity 'Auditing music library' -Completed

# Identify extra metadata fields that are present on most of the collection.
# This gives you a library-specific baseline without requiring every possible
# tag (composer, ISRC, BPM, etc.) to exist on every song.
$comparableTags = @(
    'disc', 'tracktotal', 'disctotal', 'composer', 'label', 'copyright',
    'isrc', 'bpm', 'comment', 'lyricist', 'conductor', 'sortartist', 'sortalbumartist'
)
$commonTags = [System.Collections.Generic.List[string]]::new()
$commonTagCoverage = [System.Collections.Generic.List[object]]::new()

foreach ($tagName in $comparableTags) {
    $presentCount = @($records | Where-Object { $_.Tags.ContainsKey($tagName) }).Count
    $coverage = $presentCount / $records.Count
    $commonTagCoverage.Add([pscustomobject]@{
        Tag = $tagName
        FilesWithTag = $presentCount
        CoveragePercent = [math]::Round($coverage * 100, 1)
    })

    if ($presentCount -gt 0 -and $coverage -ge $CommonTagThreshold) {
        $commonTags.Add($tagName)
    }
}

$reportRows = foreach ($record in $records) {
    $missingRequired = @(
        $RequiredTags | Where-Object {
            -not $record.Tags.ContainsKey($_) -or
            [string]::IsNullOrWhiteSpace([string]$record.Tags[$_])
        }
    )
    $missingRecommended = @(
        $RecommendedTags | Where-Object {
            -not $record.Tags.ContainsKey($_) -or
            [string]::IsNullOrWhiteSpace([string]$record.Tags[$_])
        }
    )
    $missingCommon = @(
        $commonTags | Where-Object {
            -not $record.Tags.ContainsKey($_) -or
            [string]::IsNullOrWhiteSpace([string]$record.Tags[$_])
        }
    )

    $metadataFields = @($RequiredTags + $RecommendedTags | Select-Object -Unique)
    $presentMetadataFields = @(
        $metadataFields | Where-Object {
            $record.Tags.ContainsKey($_) -and
            -not [string]::IsNullOrWhiteSpace([string]$record.Tags[$_])
        }
    ).Count
    $metadataCompleteness = if ($metadataFields.Count -gt 0) {
        [math]::Round(($presentMetadataFields / $metadataFields.Count) * 100, 1)
    }
    else {
        100.0
    }

    $issues = [System.Collections.Generic.List[string]]::new()
    if ($record.ProbeError) { $issues.Add("Could not inspect file: $($record.ProbeError)") }
    if ($missingRequired.Count -gt 0) { $issues.Add("Missing required tags: $($missingRequired -join ', ')") }
    if ($missingRecommended.Count -gt 0) { $issues.Add("Missing recommended tags: $($missingRecommended -join ', ')") }
    if ($missingCommon.Count -gt 0) { $issues.Add("Missing common library tags: $($missingCommon -join ', ')") }
    if ($record.QualityStatus -ne 'Hi-Res FLAC') { $issues.Add("Quality: $($record.QualityStatus)") }

    [pscustomobject]@{
        FilePath               = $record.FilePath
        RelativePath           = $record.RelativePath
        Title                  = $record.Tags['title']
        Artist                 = $record.Tags['artist']
        Album                  = $record.Tags['album']
        AlbumArtist            = $record.Tags['albumartist']
        Track                  = $record.Tags['track']
        Disc                   = $record.Tags['disc']
        Date                   = $record.Tags['date']
        Genre                  = $record.Tags['genre']
        Extension              = $record.Extension
        Codec                  = $record.Codec
        Container              = $record.Container
        SampleRateHz           = $record.SampleRateHz
        BitDepth               = $record.BitDepth
        Channels               = $record.Channels
        DurationSeconds        = $record.DurationSeconds
        QualityStatus          = $record.QualityStatus
        MetadataCompleteness   = $metadataCompleteness
        MissingRequiredTags    = ($missingRequired -join '; ')
        MissingRecommendedTags = ($missingRecommended -join '; ')
        MissingCommonTags      = ($missingCommon -join '; ')
        HasMetadataIssues      = ($missingRequired.Count -gt 0 -or $missingRecommended.Count -gt 0 -or $missingCommon.Count -gt 0)
        IsHiResFLAC            = ($record.QualityStatus -eq 'Hi-Res FLAC')
        HasIssues              = ($issues.Count -gt 0)
        Issues                 = ($issues -join ' | ')
        ProbeError             = $record.ProbeError
    }
}

New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null

$allReportPath = Join-Path $OutputDirectory 'music-library-audit.csv'
$issuesReportPath = Join-Path $OutputDirectory 'music-library-issues.csv'
$tagCoveragePath = Join-Path $OutputDirectory 'music-library-tag-coverage.csv'

$reportRows |
    Sort-Object @{ Expression = 'IsHiResFLAC'; Ascending = $true }, RelativePath |
    Export-Csv -LiteralPath $allReportPath -NoTypeInformation -Encoding utf8

$issueRows = @($reportRows | Where-Object { $_.HasIssues })
$issueRows |
    Sort-Object @{ Expression = 'IsHiResFLAC'; Ascending = $true }, RelativePath |
    Export-Csv -LiteralPath $issuesReportPath -NoTypeInformation -Encoding utf8

$commonTagCoverage |
    Sort-Object CoveragePercent -Descending |
    Export-Csv -LiteralPath $tagCoveragePath -NoTypeInformation -Encoding utf8

$hiResCount = @($reportRows | Where-Object { $_.IsHiResFLAC }).Count
$metadataIssueCount = @($reportRows | Where-Object { $_.HasMetadataIssues }).Count
$qualityIssueCount = @($reportRows | Where-Object { -not $_.IsHiResFLAC }).Count
$probeFailureCount = @($reportRows | Where-Object { $_.ProbeError }).Count

Write-Host ''
Write-Host 'Music library audit complete.' -ForegroundColor Green
Write-Host "Files scanned:               $($reportRows.Count)"
Write-Host "Hi-Res FLAC:                 $hiResCount"
Write-Host "Not Hi-Res FLAC:             $qualityIssueCount"
Write-Host "With metadata gaps:          $metadataIssueCount"
Write-Host "Files ffprobe could not read: $probeFailureCount"
Write-Host "Hi-Res target:               $HiResMinBitDepth-bit / $([math]::Round($HiResMinSampleRate / 1000, 1)) kHz"
Write-Host "Common-tag threshold:        $([math]::Round($CommonTagThreshold * 100))%"
Write-Host ''
Write-Host 'Reports:'
Write-Host "  Full inventory: $allReportPath"
Write-Host "  Needs attention: $issuesReportPath"
Write-Host "  Tag coverage:    $tagCoveragePath"
