$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$OutDir = Join-Path $ProjectRoot "build"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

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

Write-Host "[AegisOS] Building hardened Linux ISO & VHD inside Alpine builder..." -ForegroundColor Cyan
Push-Location $ProjectRoot
try {
    docker build --target builder -t aegis-os-builder .
    if ($LASTEXITCODE -ne 0) { throw "Docker builder failed." }

    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    cmd /c "docker rm -f aegis-extract >NUL 2>NUL"
    $ErrorActionPreference = $prevEap
    docker create --name aegis-extract aegis-os-builder | Out-Null
    try {
        docker cp "aegis-extract:/out/aegis-os.iso" (Join-Path $OutDir "aegis-os.iso")
        docker cp "aegis-extract:/out/aegis-os.vhd" (Join-Path $OutDir "aegis-os.vhd")
        docker cp "aegis-extract:/out/build-report.txt" (Join-Path $OutDir "build-report.txt")
    } finally {
        $ErrorActionPreference = "Continue"
        cmd /c "docker rm -f aegis-extract >NUL 2>NUL"
        $ErrorActionPreference = $prevEap
    }
} finally {
    Pop-Location
}

Write-Host "`n[AegisOS] Build complete!" -ForegroundColor Green
Get-Content (Join-Path $OutDir "build-report.txt")
