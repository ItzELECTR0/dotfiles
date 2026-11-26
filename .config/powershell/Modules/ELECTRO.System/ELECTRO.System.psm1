function Attempt-ElevateLastCommand {
    if (-not $env:SU) {
        Write-Error "Neither `doas` nor `sudo` is available."
        return
    }

    $lastCommand = (Get-History -Count 1).CommandLine

    $tokens = $null
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput(
        $lastCommand,
        [ref]$tokens,
        [ref]$errors
    )

    if ($errors.Count -gt 0 -or
        $ast.EndBlock.Statements.Count -ne 1 -or
        $ast.EndBlock.Statements[0] -isnot [System.Management.Automation.Language.PipelineAst]) {
        Write-Error "Cannot safely elevate this command."
        return
    }

    $command = $ast.EndBlock.Statements[0].PipelineElements[0]

    if ($command -isnot [System.Management.Automation.Language.CommandAst] -or
        $command.InvocationOperator -ne [System.Management.Automation.Language.TokenKind]::Unknown) {
        Write-Error "Only simple commands can be elevated."
        return
    }

    $exe = $command.GetCommandName()
    $args = @(
        $command.CommandElements | Select-Object -Skip 1 | ForEach-Object {
            $_.Extent.Text
        }
    )

    if (-not $exe -or $args.Count -ne ($command.CommandElements.Count - 1)) {
        Write-Error "Cannot safely parse command arguments."
        return
    }

    & $env:SU -- $exe @args
}

function Show-Clients {
    hyprctl clients
}

function Show-Monitors {
    hyprctl monitors
}

function Show-Devices {
    hyprctl devices
}

function Start-macOS {
    cd $HOME/.osx-kvm
    bash -c "$HOME/.osx-kvm/OpenCore-Boot.sh"
}

function Mount-macOS {
    bash -c "$HOME/.dotfiles/scripts/macmount.sh"
}

function Mount-Windows {
    param(
        [string]$Path,
        [switch]$Live,
        [switch]$Umount
    )

    $mountArgs = @()

    if ($Path) {
        $resolved = Resolve-Path -Path $Path -ErrorAction SilentlyContinue
        if (-not $resolved) {
            Write-Error "Image not found: $Path"
            return
        }
        $mountArgs += @("--path", $resolved.Path)
    }

    if ($Live)   { $mountArgs += "--live" }
    if ($Umount) { $mountArgs += "--umount" }

    & bash "$HOME/.dotfiles/scripts/winmount.sh" @mountArgs
}

function Clear-CustOTALogs {
    foreach ($basePath in "$HOME/.containers", "$HOME/.podman", "$HOME/.docker") {
        $logPath = Join-Path $basePath 'CustOTA/logs'
        if (Test-Path $logPath) {
            Remove-Item -Path (Join-Path $logPath '*') -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    Write-Output 'CustOTA logs cleared from the available container directories.'
}

function wineprefix($prefix, $cmd, $args) {
    & { $env:WINEPREFIX=$prefix; & $cmd $args }
}

function Test-PodmanComposeProject {
    param([Parameter(Mandatory)][string]$Path)

    foreach ($fileName in 'compose.yaml', 'compose.yml', 'docker-compose.yaml', 'docker-compose.yml') {
        if (Test-Path (Join-Path $Path $fileName)) { return $true }
    }

    return $false
}

function Invoke-PodmanProjectCommand {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Project,

        [Parameter(Mandatory)]
        [string[]]$Arguments,

        [Parameter(Mandatory)]
        [string]$Action,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]]$Failures
    )

    $command = "podman compose $($Arguments -join ' ')"

    try {
        Push-Location -LiteralPath $Project.Path -ErrorAction Stop

        try {
            # Show Compose output, including pull progress and errors.
            & podman compose @Arguments | Out-Host

            # Native command failures do not always throw PowerShell
            # exceptions, so inspect the exit code explicitly.
            $exitCode = $LASTEXITCODE

            if ($exitCode -ne 0) {
                throw "$command exited with code $exitCode."
            }
        }
        finally {
            Pop-Location
        }

        Write-Host "  ✓ $($Project.Name) $Action" -ForegroundColor Green
    }
    catch {
        $message = "$($Project.Name): $Action"
        $detail = $_.Exception.Message

        [void]$Failures.Add("$message — $detail")

        Write-Host "  ✗ $message" -ForegroundColor Red
        Write-Host "    $detail" -ForegroundColor DarkRed
    }
}

function Invoke-PodmanProjects {
    [CmdletBinding(
        DefaultParameterSetName = 'Update',
        PositionalBinding = $false
    )]
    param(
        [Parameter(ParameterSetName = 'Update')]
        [switch]$Update,

        [Parameter(Mandatory, ParameterSetName = 'Stop')]
        [switch]$Stop,

        [Parameter(Mandatory, ParameterSetName = 'Start')]
        [switch]$Start,

        [Parameter(Mandatory, ParameterSetName = 'Restart')]
        [switch]$Restart,

        [Parameter(Mandatory, ParameterSetName = 'Pull')]
        [switch]$Pull,

        [Parameter(Position = 0)]
        [string]$Name,

        [string]$BasePath = "$HOME/.containers"
    )

    if ($PSBoundParameters.Count -eq 0) {
    Write-Host ''
    Write-Host 'Podman Compose Project Manager' -ForegroundColor Cyan
    Write-Host ''
    Write-Host 'Usage: pods -Operation [ProjectName] [-BasePath Path]'
    Write-Host ''
    Write-Host 'Operations:' -ForegroundColor Yellow
    Write-Host '  -Update   Stop, pull images, and recreate containers'
    Write-Host '  -Stop     Stop containers without removing them'
    Write-Host '  -Start    Start existing stopped containers'
    Write-Host '  -Restart  Restart containers without pulling images'
    Write-Host '  -Pull     Pull images without restarting containers'
    Write-Host ''
    Write-Host 'Examples:' -ForegroundColor Yellow
    Write-Host '  pods -Update'
    Write-Host '  pods -Update Jellyfin'
    Write-Host '  pods -Stop'
    Write-Host '  pods -Start Matrix'
    Write-Host '  pods -Restart Jellyfin'
    Write-Host '  pods -Pull Immich'
    Write-Host ''
    Write-Host 'Omit ProjectName to target all configured projects.'
    Write-Host 'Use -BasePath to add a custom project search directory.'
    Write-Host ''

    return
}

    $action = $PSCmdlet.ParameterSetName
    $namedSelection = $PSBoundParameters.ContainsKey('Name')

    $managedProjects = @(
        'Jellyfin'
        'Matrix'
        'SearXNG'
        'Vaultwarden'
    )

    # Search the custom root first, then the usual locations.
    $searchRoots = @(
        $BasePath
        (Join-Path $HOME '.containers')
        (Join-Path $HOME '.podman')
        (Join-Path $HOME '.docker')
    ) | Select-Object -Unique

    if ($namedSelection -and [string]::IsNullOrWhiteSpace($Name)) {
        throw 'Project name cannot be empty.'
    }

    $requestedNames = if ($namedSelection) {
        @($Name)
    }
    else {
        $managedProjects
    }

    # Locate and validate the requested Compose projects.
    $projects = @(
        foreach ($requestedName in $requestedNames) {
            $foundProject = $null

            foreach ($root in $searchRoots) {
                if (-not (Test-Path -LiteralPath $root -PathType Container)) {
                    continue
                }

                $directory = Get-ChildItem `
                    -LiteralPath $root `
                    -Directory `
                    -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -ieq $requestedName } |
                    Select-Object -First 1

                if (
                    $null -ne $directory -and
                    (Test-PodmanComposeProject $directory.FullName)
                ) {
                    $foundProject = [pscustomobject]@{
                        Name = $directory.Name
                        Path = $directory.FullName
                    }

                    break
                }
            }

            if ($null -ne $foundProject) {
                $foundProject
            }
            elseif ($namedSelection) {
                throw "No valid Compose project named '$requestedName' was found under: $($searchRoots -join ', ')"
            }
        }
    )

    if ($projects.Count -eq 0) {
        Write-Warning 'No configured Compose projects were found.'
        return
    }

    # Define the command sequence for each operation.
    switch ($action) {
        'Update' {
            $phases = @(
                [pscustomobject]@{
                    Title          = 'Stopping containers'
                    Arguments      = @('down')
                    ResultText     = 'stopped'
                    ClearLogsAfter = $true
                }
                [pscustomobject]@{
                    Title          = 'Pulling images'
                    Arguments      = @('pull')
                    ResultText     = 'images pulled'
                    ClearLogsAfter = $false
                }
                [pscustomobject]@{
                    Title          = 'Starting containers'
                    Arguments      = @('up', '-d')
                    ResultText     = 'started'
                    ClearLogsAfter = $false
                }
            )
        }

        'Stop' {
            $phases = @(
                [pscustomobject]@{
                    Title          = 'Stopping containers'
                    Arguments      = @('stop')
                    ResultText     = 'stopped'
                    ClearLogsAfter = $false
                }
            )
        }

        'Start' {
            $phases = @(
                [pscustomobject]@{
                    Title          = 'Starting containers'
                    Arguments      = @('start')
                    ResultText     = 'started'
                    ClearLogsAfter = $false
                }
            )
        }

        'Restart' {
            $phases = @(
                [pscustomobject]@{
                    Title          = 'Restarting containers'
                    Arguments      = @('restart')
                    ResultText     = 'restarted'
                    ClearLogsAfter = $false
                }
            )
        }

        'Pull' {
            $phases = @(
                [pscustomobject]@{
                    Title          = 'Pulling images'
                    Arguments      = @('pull')
                    ResultText     = 'images pulled'
                    ClearLogsAfter = $false
                }
            )
        }
    }

    $totalSteps = $projects.Count * $phases.Count
    $currentStep = 0
    $phaseNumber = 0

    $failures = [System.Collections.Generic.List[string]]::new()

    $target = if ($namedSelection) {
        $projects[0].Name
    }
    else {
        'all configured projects'
    }

    Write-Host "Podman projects: $action ($target)" -ForegroundColor Cyan
    Write-Host ''

    foreach ($phase in $phases) {
        $phaseNumber++

        Write-Host "Phase $phaseNumber/$($phases.Count): $($phase.Title)..." `
            -ForegroundColor Yellow

        foreach ($project in $projects) {
            $currentStep++

            $percentComplete = [int][Math]::Floor(
                (($currentStep - 1) / $totalSteps) * 100
            )

            Write-Progress `
                -Id 1 `
                -Activity "Podman Projects: $action" `
                -Status "Step $currentStep/$totalSteps — $($phase.Title): $($project.Name)" `
                -PercentComplete $percentComplete

            Invoke-PodmanProjectCommand `
                -Project $project `
                -Arguments $phase.Arguments `
                -Action $phase.ResultText `
                -Failures $failures

            Write-Progress `
                -Id 1 `
                -Activity "Podman Projects: $action" `
                -Status "Completed step $currentStep/$totalSteps" `
                -PercentComplete ([int](100 * $currentStep / $totalSteps))
        }

        if ($phase.ClearLogsAfter) {
            Clear-CustOTALogs
        }

        Write-Host ''
    }

    Write-Progress -Id 1 -Activity "Podman Projects: $action" -Completed

    if ($failures.Count -eq 0) {
        Write-Host "Podman operation '$action' completed." `
            -ForegroundColor Green
    }
    else {
        Write-Host "$($failures.Count) command(s) failed:" `
            -ForegroundColor Red

        foreach ($failure in $failures) {
            Write-Host "  - $failure" -ForegroundColor Red
        }
    }
}

function Update-EFIstub {
    $tmp = "/tmp/systemd.pkg.tar.zst"
    $url = "https://geo.mirror.pkgbuild.com/core/os/x86_64/" +
       (curl -s https://geo.mirror.pkgbuild.com/core/os/x86_64/ |
        grep -oP 'systemd-[0-9][^"]+pkg.tar.zst' |
        sort -V |
        tail -n 1)

    if (-not $url) {
        Write-Error "Failed to fetch systemd package URL"
        return
    }

    Write-Host "Downloading..." -NoNewline
    curl -fsL $url -o $tmp
    if ($LASTEXITCODE -eq 0) {
    Write-Host " done"
    } else {
        Write-Host " failed"
        Write-Error "Download failed"
        return
    }

    doas mkdir -p /usr/lib/systemd/boot/efi

    if (Test-Path /usr/lib/systemd/boot/efi/linuxx64.efi.stub) {
        Write-Host "EFI stub found. Replacing..."
        doas rm -f /usr/lib/systemd/boot/efi/linuxx64.efi.stub
    }else {
        Write-Host "EFI stub does not exist. Extracting..."
    }

    doas tar -I zstd -xf $tmp -C /usr/lib/systemd/boot/efi --strip-components=5 usr/lib/systemd/boot/efi/linuxx64.efi.stub

    Remove-Item $tmp
    Write-Host "EFI stub updated."
}

function Update-AUR {
    paru -S --rebuild=all $(pacman -Qm | awk '$1 ~ /-git$/ {print $1}')
}

function Update-AURgitPackage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$PackageName,

        [switch]$CleanBuild,
        [switch]$ClearSource,
        [switch]$NoConfirm
    )

    begin {
        function Test-CommandExists {
            param([string]$Name)
            return $null -ne (Get-Command $Name -ErrorAction SilentlyContinue)
        }

        $AurHelper = $null

        if (Test-CommandExists "paru") {
            $AurHelper = "paru"
        }
        elseif (Test-CommandExists "yay") {
            $AurHelper = "yay"
        }
        else {
            throw "Neither paru nor yay is installed or available in PATH."
        }

        foreach ($cmd in @("git", "makepkg")) {
            if (-not (Test-CommandExists $cmd)) {
                throw "$cmd is not installed or not in PATH."
            }
        }

        Write-Host "Using AUR helper: $AurHelper" -ForegroundColor DarkGray
    }

    process {
        Write-Host "Updating AUR package: $PackageName" -ForegroundColor Cyan

        $cacheDir = Join-Path $HOME ".cache/$AurHelper/clone/$PackageName"

        if (-not (Test-Path $cacheDir)) {
            Write-Host "Package cache does not exist. Cloning/building fresh..." -ForegroundColor Yellow

            $aurArgs = @("-S"; "--needed"; $PackageName)
            if ($NoConfirm) { $aurArgs += "--noconfirm" }

            & $AurHelper @aurArgs

            if ($LASTEXITCODE -ne 0) {
                throw "$AurHelper failed to install $PackageName"
            }

            return
        }

        Push-Location $cacheDir

        try {
            # PKGBUILD repo update
            Write-Host "Pulling latest PKGBUILD changes..." -ForegroundColor Yellow

            & git fetch --all --prune
            & git reset --hard HEAD
            & git clean -fdx --exclude=src

            & git pull --rebase

            if ($LASTEXITCODE -ne 0) {
                Write-Host "Warning: git pull failed (network issue?). Rebuilding with existing PKGBUILD." -ForegroundColor Yellow
            }

            # Source update (best-effort)
            Write-Host "Fetching upstream sources..." -ForegroundColor Yellow

            $fetchArgs = @("-o"; "--noprepare")
            if ($NoConfirm) { $fetchArgs += "--noconfirm" }

            & makepkg @fetchArgs

            if ($LASTEXITCODE -ne 0) {
                Write-Host "Warning: source fetch failed (network issue?). Rebuilding with existing sources." -ForegroundColor Yellow
            }

            # Optional cleanup
            if ($CleanBuild) {
                Write-Host "Cleaning old build artifacts..." -ForegroundColor Yellow

                if (Test-Path "pkg") {
                    Remove-Item "pkg" -Recurse -Force -ErrorAction SilentlyContinue
                }

                Get-ChildItem -Force |
                    Where-Object { $_.Name -match '\.pkg\.tar' } |
                    Remove-Item -Force -ErrorAction SilentlyContinue
            }

            if ($ClearSource) {
                Write-Host "Clearing source directory..." -ForegroundColor Yellow

                if (Test-Path "src") {
                    Remove-Item "src" -Recurse -Force -ErrorAction SilentlyContinue
                }
            }

            # Build (no install)
            Write-Host "Building package..." -ForegroundColor Green

            # Drop -e if source was cleared
            $makepkgArgs = if ($ClearSource) {
                @("-s"; "--force")
            } else {
                @("-se"; "--force")
            }
            if ($NoConfirm) { $makepkgArgs += "--noconfirm" }

            & makepkg @makepkgArgs

            if ($LASTEXITCODE -ne 0) {
                throw "makepkg build failed for $PackageName"
            }

            $builtPackages = Get-ChildItem -Force |
                Where-Object { $_.Name -match '\.pkg\.tar' } |
                Select-Object -ExpandProperty FullName

            if (-not $builtPackages) {
                throw "Build appeared to succeed but no .pkg.tar file was found in $cacheDir"
            }

            # Install
            Write-Host "Installing built package(s)..." -ForegroundColor Green

            $pacmanArgs = @("-U")
            if ($NoConfirm) { $pacmanArgs += "--noconfirm" }
            $pacmanArgs += $builtPackages

            & doas pacman @pacmanArgs

            if ($LASTEXITCODE -ne 0) {
                Write-Host ""
                Write-Host "Installation failed for $PackageName." -ForegroundColor Red
                Write-Host "The built package(s) are still available at:" -ForegroundColor Yellow

                $builtPackages | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }

                Write-Host ""
                Write-Host "To retry installation manually:" -ForegroundColor DarkGray
                Write-Host "  doas pacman -U $($builtPackages -join ' ')" -ForegroundColor DarkGray

                throw "pacman failed to install $PackageName (exit $LASTEXITCODE)"
            }

            # Post-install cleanup (only on success)
            Write-Host "Cleaning up built package artifacts..." -ForegroundColor DarkGray

            $builtPackages | ForEach-Object {
                Remove-Item $_ -Force -ErrorAction SilentlyContinue
            }

            Write-Host "Successfully updated $PackageName" -ForegroundColor Green
        }
        finally {
            Pop-Location
        }
    }
}

function Update-ElectricAUR {
    param (
        [string]$RepoPath = "$HOME/Development/Repositories/electric-aur",
        [string]$RepoName = "electric-aur"
    )

    if (-not (Test-Path $RepoPath)) {
        Write-Error "Path does not exist: $RepoPath"
        return
    }

    Push-Location $RepoPath
    try {
        # Generate missing .SRCINFO files
        $pkgbuildRoot = Join-Path $RepoPath "PKGBUILDs"

        if (Test-Path $pkgbuildRoot) {
            $pkgbuildDirs = Get-ChildItem $pkgbuildRoot -Directory

            foreach ($dir in $pkgbuildDirs) {
                $pkgbuild = Join-Path $dir.FullName "PKGBUILD"
                $srcinfo = Join-Path $dir.FullName ".SRCINFO"

                if (-not (Test-Path $pkgbuild)) {
                    continue
                }

                if (Test-Path $srcinfo) {
                    continue
                }

                Write-Host "Generating .SRCINFO for $($dir.Name)..."

                Push-Location $dir.FullName
                try {
                    $generated = makepkg --printsrcinfo

                    if ($LASTEXITCODE -ne 0) {
                        throw "makepkg failed for $($dir.Name) (exit $LASTEXITCODE)"
                    }

                    if (-not $generated) {
                        throw "makepkg produced empty .SRCINFO for $($dir.Name)"
                    }

                    $generated | Set-Content -Path ".SRCINFO" -Encoding utf8NoBOM

                    Write-Host "  Generated .SRCINFO"
                }
                finally {
                    Pop-Location
                }
            }
        }
        else {
            Write-Warning "PKGBUILDs directory not found."
        }

        # Update pacman repository database
        $repoDb = "$RepoName.db.tar.gz"

        $packages = @(Get-ChildItem -File | Where-Object Name -match '\.pkg\.tar(\.\w+)?$')

        if (Test-Path $repoDb) {
            $dbEntries = @(bsdtar -xOf $repoDb '*/desc' |
                Select-String '^%NAME%$' -Context 0,1 |
                ForEach-Object { $_.Context.PostContext[0].Trim() })

            $presentNames = @($packages | ForEach-Object {
                bsdtar -xOf $_.Name .PKGINFO |
                    Select-String '^pkgname = (.+)$' |
                    ForEach-Object { $_.Matches[0].Groups[1].Value.Trim() }
            })

            $stale = @($dbEntries | Where-Object { $_ -notin $presentNames })

            if ($stale.Count -gt 0) {
                Write-Host "Removing stale entries: $($stale -join ', ')"
                repo-remove $repoDb @stale
                if ($LASTEXITCODE -ne 0) {
                    throw "repo-remove failed (exit $LASTEXITCODE)"
                }
            }
        }

        if ($packages.Count -eq 0) {
            Write-Warning "No packages found."
            return
        }

        Write-Host "Adding/updating packages..."
        repo-add $repoDb @($packages.Name)

        if ($LASTEXITCODE -ne 0) {
            throw "repo-add failed (exit $LASTEXITCODE)"
        }

        Write-Host "Repository updated: $repoDb"
    }
    finally {
        Pop-Location
    }
}

function Update-Flatpak {
    flatpak update
    flatpak uninstall --unused
}

function Update-DKMS {
    foreach ($kernel in (Get-ChildItem -Directory /lib/modules/).Name) {
        $moduleDir = "/usr/lib/modules/$kernel"

        # Skip kernels that don't have headers installed.
        $hasHeaders = (
            (Test-Path "$moduleDir/build" -PathType Container) -or
            (Test-Path "$moduleDir/source" -PathType Container)
        )

        if (-not $hasHeaders) {
            Write-Host "=== Skipping DKMS for: $kernel (no kernel headers) ==="
            continue
        }

        $status = dkms status -k $kernel

        if ($LASTEXITCODE -ne 0) {
            throw "Failed to check DKMS status for kernel: $kernel"
        }

        $pending = @($status | Where-Object { $_ -match ':\s*(added|built)\s*$' })

        if ($pending.Count -eq 0) {
            continue
        }

        Write-Host "=== Building DKMS for: $kernel ==="
        doas dkms autoinstall -k $kernel

        if ($LASTEXITCODE -ne 0) {
            throw "DKMS failed for kernel: $kernel"
        }
    }
}

function Update-System {
    Update-DKMS
    Write-Host "=== Updating initramfs and Limine entries ==="
    doas limine-mkinitcpio

    if ($LASTEXITCODE -ne 0) {
        throw "Limine update failed!"
    }
}

function Upgrade-System {
    Write-Host "=== Updating system packages ==="
    paru -Syyu --noconfirm
    Update-DKMS
    Update-System
}

Export-ModuleMember -Function *
