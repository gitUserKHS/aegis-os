$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $ProjectRoot

function Ensure-Docker {
    $prev = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $sv = cmd /c "docker version --format {{.Server.Version}} 2>NUL"
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    if ($code -eq 0 -and $sv) { return }
    $DockerDesktop = "C:\Program Files\Docker\Docker\Docker Desktop.exe"
    if (Test-Path $DockerDesktop) {
        Write-Host "[AegisOS] Starting Docker Desktop..." -ForegroundColor Cyan
        Start-Process $DockerDesktop
        for ($i = 0; $i -lt 45; $i++) {
            Start-Sleep -Seconds 2
            $ErrorActionPreference = "Continue"
            $sv = cmd /c "docker version --format {{.Server.Version}} 2>NUL"
            $code = $LASTEXITCODE
            $ErrorActionPreference = $prev
            if ($code -eq 0 -and $sv) { return }
        }
    }
    throw "Docker Engine is not running."
}

Ensure-Docker

# Avoid port 6080 conflict if NanoOS container is still running
$prevEap = $ErrorActionPreference
$ErrorActionPreference = "Continue"
cmd /c "docker rm -f nano-os-gui >NUL 2>NUL"
$ErrorActionPreference = $prevEap

Write-Host "[AegisOS] Building & starting Docker Web-GUI VM..." -ForegroundColor Cyan
docker compose -p aegis-os up -d --build
if ($LASTEXITCODE -ne 0) { throw "docker compose up failed." }

Write-Host "`n[AegisOS] Ready! Open http://localhost:6080 in your browser." -ForegroundColor Green
Start-Process "http://localhost:6080"
