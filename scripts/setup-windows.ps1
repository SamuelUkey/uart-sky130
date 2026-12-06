# =============================================================================
#  setup-windows.ps1 — check the Windows-side prerequisites for OpenLane
#
#  This does NOT install Docker Desktop (it is a GUI installer). It reports
#  what is missing and prints the exact next steps.
#
#  Usage (PowerShell):
#    powershell -ExecutionPolicy Bypass -File scripts\setup-windows.ps1
# =============================================================================

Write-Host "=== uart-sky130 :: Windows prerequisite check ===" -ForegroundColor Cyan

# --- WSL ---------------------------------------------------------------------
Write-Host "`n[1/3] WSL2 / Ubuntu" -ForegroundColor Yellow
$wsl = Get-Command wsl -ErrorAction SilentlyContinue
if (-not $wsl) {
    Write-Host "  MISSING: WSL. Run (as Administrator):" -ForegroundColor Red
    Write-Host "    wsl --install -d Ubuntu" -ForegroundColor White
} else {
    $env:WSL_UTF8 = 1
    $distros = (wsl -l -q 2>$null) -split "`r?`n" | Where-Object { $_.Trim() -ne "" }
    if ($distros -match "Ubuntu") {
        Write-Host "  OK: Ubuntu distro found." -ForegroundColor Green
    } else {
        Write-Host "  MISSING Ubuntu distro. Run (as Administrator):" -ForegroundColor Red
        Write-Host "    wsl --install -d Ubuntu" -ForegroundColor White
    }
}

# --- Docker ------------------------------------------------------------------
Write-Host "`n[2/3] Docker Desktop" -ForegroundColor Yellow
$docker = Get-Command docker -ErrorAction SilentlyContinue
if (-not $docker) {
    Write-Host "  MISSING: docker on PATH." -ForegroundColor Red
    Write-Host "  Install Docker Desktop (keep 'Use WSL 2 instead of Hyper-V'):" -ForegroundColor White
    Write-Host "    https://www.docker.com/products/docker-desktop/" -ForegroundColor White
    Write-Host "  Then enable Settings > Resources > WSL Integration > Ubuntu." -ForegroundColor White
} else {
    Write-Host "  OK: docker found." -ForegroundColor Green
    try {
        docker run --rm hello-world *> $null
        if ($LASTEXITCODE -eq 0) {
            Write-Host "  OK: Docker daemon responds." -ForegroundColor Green
        } else {
            Write-Host "  WARN: Docker is installed but the daemon is not responding. Start Docker Desktop." -ForegroundColor DarkYellow
        }
    } catch {
        Write-Host "  WARN: could not run 'docker run hello-world'." -ForegroundColor DarkYellow
    }
}

# --- Simulator ---------------------------------------------------------------
Write-Host "`n[3/3] Icarus Verilog (optional, for local simulation)" -ForegroundColor Yellow
if (Get-Command iverilog -ErrorAction SilentlyContinue) {
    Write-Host "  OK: iverilog found." -ForegroundColor Green
} else {
    Write-Host "  Not found. Install one of:" -ForegroundColor DarkYellow
    Write-Host "    choco install iverilog -y" -ForegroundColor White
    Write-Host "    https://github.com/YosysHQ/oss-cad-suite-build/releases" -ForegroundColor White
}

Write-Host "`nNext: open Ubuntu and run  bash scripts/setup-wsl.sh" -ForegroundColor Cyan
