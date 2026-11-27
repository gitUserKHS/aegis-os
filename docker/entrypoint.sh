#!/bin/bash
set -euo pipefail

websockify --web /usr/share/novnc 6080 127.0.0.1:5900 &

ACCEL_ARGS="-accel tcg,thread=multi -cpu qemu64"
if [ -e /dev/kvm ] && [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
    ACCEL_ARGS="-enable-kvm -cpu host"
fi

echo "[AegisOS Container] Starting QEMU ($ACCEL_ARGS)..."
exec qemu-system-x86_64 \
    -m 1024M -smp 2 $ACCEL_ARGS \
    -cdrom /os/aegis-os.iso -boot d \
    -device VGA,xres=1280,yres=720 -usb -device usb-tablet \
    -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
    -serial stdio -vnc 127.0.0.1:0 -no-reboot
