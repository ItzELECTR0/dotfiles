function Update-SystemDaily {
    paru -Syu --ignoredevel krita-git,photocraft-git,vectorcraft-git,wordcraft-git,deckcraft-git,gridcraft-git
}

function Update-SystemWeekly {
    paru -Syu
}

function Start-PodmanContainerUpdate {
    param(
        [string]$BasePath = "$HOME/.containers"
    )
    
    $containers = @(
        "Jellyfin",
        "Matrix",
        "SearXNG",
        "Vaultwarden"
    )
    
    $basePaths = @($BasePath, "$HOME/.containers", "$HOME/.podman", "$HOME/.docker") | Select-Object -Unique
    $projects = @(
        foreach ($container in $containers) {
            foreach ($root in $basePaths) {
                $containerPath = Join-Path $root $container
                if ((Test-Path $containerPath) -and (Test-PodmanComposeProject $containerPath)) {
                    [pscustomobject]@{ Name = $container; Path = $containerPath }
                    break
                }
            }
        }
    )

    $totalSteps = $projects.Count * 3
    $currentStep = 0
    
    Write-Host "Starting Podman container updates..." -ForegroundColor Cyan
    Write-Host ""
    
    # Phase 1: Stop all containers
    Write-Host "Phase 1: Stopping containers..." -ForegroundColor Yellow
    foreach ($project in $projects) {
        $currentStep++
        $container = $project.Name
        $containerPath = $project.Path
        
        Write-Progress -Activity "Updating Podman Containers" -Status "Stopping $container" -PercentComplete (($currentStep / $totalSteps) * 100)
        
        Push-Location $containerPath
        try {
            podman compose down 2>&1 | Out-Null
            Write-Host "  ✓ $container stopped" -ForegroundColor Green
        }
        catch {
            Write-Error "  ✗ $container failed to stop: $($_.Exception.Message)"
        }
        finally {
            Pop-Location
        }
    }
    
    Clear-CustOTALogs
    Write-Host ""
    
    # Phase 2: Pull all images
    Write-Host "Phase 2: Pulling images..." -ForegroundColor Yellow
    foreach ($project in $projects) {
        $currentStep++
        $container = $project.Name
        $containerPath = $project.Path
        
        Write-Progress -Activity "Updating Podman Containers" -Status "Pulling images for $container" -PercentComplete (($currentStep / $totalSteps) * 100)
        
        Push-Location $containerPath
        try {
            podman compose pull 2>&1 | Out-Null
            Write-Host "  ✓ $container images pulled" -ForegroundColor Green
        }
        catch {
            Write-Error "  ✗ $container failed to pull: $($_.Exception.Message)"
        }
        finally {
            Pop-Location
        }
    }
    
    Write-Host ""
    
    # Phase 3: Start all containers
    Write-Host "Phase 3: Starting containers..." -ForegroundColor Green
    foreach ($project in $projects) {
        $currentStep++
        $container = $project.Name
        $containerPath = $project.Path
        
        Write-Progress -Activity "Updating Podman Containers" -Status "Starting $container" -PercentComplete (($currentStep / $totalSteps) * 100)
        
        Push-Location $containerPath
        try {
            podman compose up -d 2>&1 | Out-Null
            Write-Host "  ✓ $container started" -ForegroundColor Green
        }
        catch {
            Write-Error "  ✗ $container failed to start: $($_.Exception.Message)"
        }
        finally {
            Pop-Location
        }
    }
    
    Write-Progress -Activity "Updating Podman Containers" -Completed
    Write-Host ""
    Write-Host "All containers updated" -ForegroundColor Green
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

    $repoDb = "$RepoName.db.tar.gz"

    $packages = Get-ChildItem -Filter "*.pkg.tar.*"

    if ($packages.Count -eq 0) {
        Write-Warning "No packages found."
        Pop-Location
        return
    }

    if (Test-Path $repoDb) {
        Write-Host "Cleaning old entries from repo..."

        $currentEntries = tar -xOf $repoDb */desc 2>$null |
            Select-String "%NAME%" -Context 0,1 |
            ForEach-Object { $_.Context.PostContext[0].Trim() }

        $currentPkgNames = $packages | ForEach-Object {
            tar -xOf $_ .PKGINFO 2>$null |
            Select-String "^pkgname = " |
            ForEach-Object { ($_ -split " = ")[1].Trim() }
        }

        $currentPkgNames = $currentPkgNames | Sort-Object -Unique

        foreach ($entry in $currentEntries) {
            if ($entry -notin $currentPkgNames) {
                Write-Host "Removing stale package: $entry"
                repo-remove $repoDb $entry | Out-Null
            }
        }
    }

    Write-Host "Adding/updating packages..."

    repo-add $repoDb ($packages | ForEach-Object { $_.Name })

    Write-Host "Repository updated: $repoDb"

    Pop-Location
}

function Update-Flatpak {
    flatpak update
    flatpak uninstall --unused
}

function Update-DKMS {
    foreach ($kernel in (Get-ChildItem /lib/modules/).Name) {
        Write-Host "=== Building DKMS for: $kernel ==="
        doas dkms autoinstall -k $kernel
    }
}

function Update-System {
    Update-DKMS
    doas mkinitcpio -P
    doas grub-mkconfig -o /boot/grub/grub.cfg
}

function Upgrade-System {
    paru -Syyu --noconfirm
    Update-DKMS
    doas mkinitcpio -P
    doas grub-mkconfig -o /boot/grub/grub.cfg
}