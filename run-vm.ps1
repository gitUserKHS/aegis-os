param(
    [switch]$InstallQemu,
    [switch]$UseVhd
)
$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$IsoPath = Join-Path $ProjectRoot "build\aegis-os.iso"
$VhdPath = Join-Path $ProjectRoot "build\aegis-os.vhd"

if (!(Test-Path $IsoPath) -or !(Test-Path $VhdPath)) {
    & (Join-Path $ProjectRoot "build.ps1")
}

function Find-Qemu {
    $cmd = Get-Command "qemu-system-x86_64" -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    foreach ($c in @(
        "C:\Program Files\qemu\qemu-system-x86_64.exe",
        "C:\Program Files (x86)\qemu\qemu-system-x86_64.exe"
    )) {
        if (Test-Path $c) { return $c }
    }
    return $null
}

$Qemu = Find-Qemu
if (-not $Qemu -and $InstallQemu) {
    Write-Host "[AegisOS] Installing QEMU via winget..." -ForegroundColor Cyan
    winget install -e --id SoftwareFreedomConservancy.QEMU --accept-source-agreements --accept-package-agreements
    $Qemu = Find-Qemu
}

if (-not $Qemu) {
    Write-Host "QEMU가 설치되어 있지 않습니다." -ForegroundColor Yellow
    Write-Host "  1) 자동 설치 후 실행: .\run-vm.ps1 -InstallQemu"
    Write-Host "  2) Docker 웹 GUI 실행: .\run-docker.ps1"
    Write-Host "  3) Hyper-V (1세대) / VirtualBox: build\aegis-os.vhd 또는 build\aegis-os.iso 사용"
    exit 1
}

if ($UseVhd) {
    Write-Host "[AegisOS] Booting Fixed VHD ($VhdPath) in QEMU..." -ForegroundColor Green
    & $Qemu -m 1024M -smp 2 -drive "file=$VhdPath,format=vpc,if=ide" -device VGA,xres=1280,yres=720 -usb -device usb-tablet -netdev user,id=n0 -device virtio-net-pci,netdev=n0 -serial stdio -no-reboot
} else {
    Write-Host "[AegisOS] Booting Hybrid ISO ($IsoPath) in QEMU..." -ForegroundColor Green
    & $Qemu -m 1024M -smp 2 -cdrom $IsoPath -boot d -device VGA,xres=1280,yres=720 -usb -device usb-tablet -netdev user,id=n0 -device virtio-net-pci,netdev=n0 -serial stdio -no-reboot
}
