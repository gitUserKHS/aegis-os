#!/bin/sh
set -eu

WORK=/work
ROOTFS=$WORK/rootfs
INITRAMFS=$WORK/initramfs
ISO=$WORK/iso
OUT=/out

rm -rf "$WORK" "$OUT"
mkdir -p "$ROOTFS" "$INITRAMFS" "$ISO/boot/isolinux" "$ISO/aegis" "$OUT"

echo "[1/9] Bootstrapping minimal Alpine 3.20 rootfs..."
mkdir -p "$ROOTFS/etc/apk/keys"
cp -a /etc/apk/keys/* "$ROOTFS/etc/apk/keys/"
apk --root "$ROOTFS" --initdb --arch x86_64 \
    --keys-dir /etc/apk/keys \
    --repositories-file /etc/apk/repositories \
    add --no-cache \
    alpine-baselayout busybox musl kmod eudev util-linux iproute2 \
    nftables bubblewrap doas curl ca-certificates htop procps-ng \
    libcap-utils linux-firmware-none linux-lts \
    xorg-server xinit xauth xrandr xsetroot xkeyboard-config \
    xf86-video-fbdev xf86-video-vesa xf86-input-libinput xf86-input-evdev \
    dbus dbus-x11 openbox tint2 feh rofi lxterminal pcmanfm mousepad \
    dillo galculator gtk+3.0 py3-gobject3 adwaita-icon-theme \
    font-dejavu font-jetbrains-mono-vf fontconfig

echo "[2/9] Installing NanumGothic Korean font & refreshing font cache..."
mkdir -p "$ROOTFS/usr/share/fonts/nanum"
cp /src/assets/NanumGothic-Regular.ttf "$ROOTFS/usr/share/fonts/nanum/NanumGothic-Regular.ttf"

echo "[3/9] Extracting vmlinuz & detecting kernel version..."
KVER=$(basename "$(ls -d "$ROOTFS"/lib/modules/* | head -n 1)")
cp "$ROOTFS"/boot/vmlinuz-lts "$ISO/boot/vmlinuz"
rm -rf "$ROOTFS/boot/"*
echo "Kernel version: $KVER"

echo "[4/9] Applying AegisOS security, init, and desktop overlays..."
cp -a /src/overlay/* "$ROOTFS/"
# Move initramfs/init out of rootfs into initramfs staging
mkdir -p "$INITRAMFS/bin" "$INITRAMFS/sbin" "$INITRAMFS/etc" "$INITRAMFS/proc" \
         "$INITRAMFS/sys" "$INITRAMFS/dev" "$INITRAMFS/mnt/media" \
         "$INITRAMFS/mnt/squash" "$INITRAMFS/mnt/rw" "$INITRAMFS/newroot" "$INITRAMFS/lib"
mv "$ROOTFS/initramfs/init" "$INITRAMFS/init"
rmdir "$ROOTFS/initramfs"

# Normalize line endings & permissions ONLY on our text scripts/configs (never touch ELF binaries in /sbin!)
find "$ROOTFS/usr/local/bin" "$ROOTFS/etc/aegis" \
     "$ROOTFS/etc/sysctl.d" "$ROOTFS/etc/doas.d" "$ROOTFS/etc/nftables.nft" \
     "$ROOTFS/home/aegis/.config" \
     -type f -exec sed -i 's/\r$//' {} + 2>/dev/null || true
sed -i 's/\r$//' "$ROOTFS/sbin/aegis-init" "$INITRAMFS/init"
chmod 755 "$INITRAMFS/init" "$ROOTFS/sbin/aegis-init" \
          "$ROOTFS/usr/local/bin/aegis-sandbox" \
          "$ROOTFS/usr/local/bin/aegis-audit" \
          "$ROOTFS/usr/local/bin/aegis-audit-root" \
          "$ROOTFS/usr/local/bin/aegis-fetch" \
          "$ROOTFS/usr/local/bin/aegis-center" \
          "$ROOTFS/etc/aegis/xsession" \
          "$ROOTFS/etc/aegis/udhcpc.script"

echo "[5/9] Hardening users, permissions, and SUID surface..."
mkdir -p "$ROOTFS/home/aegis/Sandbox" "$ROOTFS/home/aegis/Documents" \
         "$ROOTFS/etc/doas.d" "$ROOTFS/etc/sysctl.d" "$ROOTFS/usr/share/aegis"
# Create unprivileged user 'aegis' (UID 1000) and lock root password
echo "aegis:x:1000:1000:Aegis User:/home/aegis:/bin/sh" >> "$ROOTFS/etc/passwd"
echo "aegis:x:1000:" >> "$ROOTFS/etc/group"
echo "aegis:!::0:::::" >> "$ROOTFS/etc/shadow"
sed -i 's/^root:[^:]*:/root:!:/' "$ROOTFS/etc/shadow"
sed -i 's/^\(video:.*\)$/\1,aegis/; s/^\(input:.*\)$/\1,aegis/; s/^\(audio:.*\)$/\1,aegis/' "$ROOTFS/etc/group" 2>/dev/null || true
sed -i 's/,$//' "$ROOTFS/etc/group"
chmod 700 "$ROOTFS/root"
chmod 600 "$ROOTFS/etc/doas.d/aegis.conf"
chown -R 1000:1000 "$ROOTFS/home/aegis"

# Strip unnecessary SUID/SGID bits except doas and Xorg wrapper if present
find "$ROOTFS" -perm /6000 ! -name "doas" -exec chmod a-s {} + || true

echo "[6/9] Building minimal hardened initramfs..."
mkdir -p "$INITRAMFS/usr"
ln -sf ../lib "$INITRAMFS/usr/lib"
cp -a "$ROOTFS/bin/busybox" "$INITRAMFS/bin/busybox"
KMOD_BIN="$ROOTFS/bin/kmod"
[ -f "$ROOTFS/sbin/kmod" ] && KMOD_BIN="$ROOTFS/sbin/kmod"
cp -a "$KMOD_BIN" "$INITRAMFS/sbin/kmod"
ln -sf /sbin/kmod "$INITRAMFS/sbin/modprobe"
ln -sf /sbin/kmod "$INITRAMFS/sbin/depmod"
for applet in sh mount umount mkdir mknod sleep switch_root ls cat grep sed awk tr cut dmesg seq test '['; do
    ln -sf /bin/busybox "$INITRAMFS/bin/$applet"
done
# Copy musl dynamic linker & exact shared library dependencies (dereferenced with -L)
cp -L "$ROOTFS"/lib/ld-musl-*.so.1 "$INITRAMFS/lib/ld-musl-x86_64.so.1"
ln -sf ld-musl-x86_64.so.1 "$INITRAMFS/lib/libc.musl-x86_64.so.1"
for bin in "$ROOTFS/bin/busybox" "$KMOD_BIN"; do
    for lib in $(ldd "$bin" 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i ~ /^\//) print $i}'); do
        rel=${lib#/}
        bname=$(basename "$lib")
        case "$bname" in
            ld-musl-*|libc.musl-*) continue ;;
        esac
        if [ -e "$ROOTFS/$rel" ]; then
            cp -L "$ROOTFS/$rel" "$INITRAMFS/lib/$bname"
        elif [ -e "$lib" ]; then
            cp -L "$lib" "$INITRAMFS/lib/$bname"
        fi
    done
done

python3 /src/scripts/prune_modules.py --initramfs "$ROOTFS" "$INITRAMFS" "$KVER"
chroot "$INITRAMFS" /sbin/modprobe -S "$KVER" -n -v ata_piix >/dev/null
chroot "$INITRAMFS" /sbin/modprobe -S "$KVER" -n -v squashfs >/dev/null
( cd "$INITRAMFS" && find . -print0 | cpio --null -ov --format=newc 2>/dev/null | gzip -9 > "$ISO/boot/initramfs.img" )

echo "[7/9] Pruning rootfs kernel modules, docs, and caches..."
python3 /src/scripts/prune_modules.py "$ROOTFS" "$KVER"
rm -rf "$ROOTFS"/usr/share/doc/* "$ROOTFS"/usr/share/man/* "$ROOTFS"/usr/share/info/* \
       "$ROOTFS"/usr/share/gtk-doc/* "$ROOTFS"/var/cache/apk/* "$ROOTFS"/usr/include/* \
       "$ROOTFS"/usr/share/icons/Adwaita/512x512 "$ROOTFS"/usr/share/icons/Adwaita/256x256 \
       "$ROOTFS"/usr/share/icons/Adwaita/cursors 2>/dev/null || true
find "$ROOTFS/usr/lib" -type d -name "__pycache__" -exec rm -rf {} + 2>/dev/null || true
# Keep only English & Korean locale data
if [ -d "$ROOTFS/usr/share/locale" ]; then
    find "$ROOTFS/usr/share/locale" -mindepth 1 -maxdepth 1 ! -name "ko*" ! -name "en*" -exec rm -rf {} + 2>/dev/null || true
fi
fc-cache -f --sysroot="$ROOTFS" 2>/dev/null || true

echo "[8/9] Generating wallpaper, metadata, and zstd SquashFS..."
python3 /src/scripts/gen_wallpaper.py "$ROOTFS/usr/share/aegis/wallpaper.png"
PKG_COUNT=$(grep -c '^P:' "$ROOTFS/lib/apk/db/installed" || echo 0)
cat > "$ROOTFS/etc/aegis-release" << EOF
NAME="AegisOS"
VERSION="1.0"
KERNEL="$KVER"
ARCH="x86_64"
PACKAGES="$PKG_COUNT"
SECURITY="RO-SquashFS+nftables+bwrap+sysctl+hidepid2+noexec-tmp"
EOF

mksquashfs "$ROOTFS" "$ISO/aegis/rootfs.squashfs" \
    -comp zstd -Xcompression-level 19 -b 262144 -noappend -quiet

echo "[9/9] Packing hybrid bootable ISO + Fixed VHD..."
ISOLINUX_BIN=$(find /usr/share/syslinux -name "isolinux.bin" | head -n 1)
LDLINUX_C32=$(find /usr/share/syslinux -name "ldlinux.c32" | head -n 1)
ISOHDPFX_BIN=$(find /usr/share/syslinux -name "isohdpfx.bin" | head -n 1)
cp "$ISOLINUX_BIN" "$ISO/boot/isolinux/isolinux.bin"
cp "$LDLINUX_C32" "$ISO/boot/isolinux/ldlinux.c32"
cat > "$ISO/boot/isolinux/isolinux.cfg" << 'EOF'
DEFAULT aegis
TIMEOUT 10
PROMPT 0

LABEL aegis
    LINUX /boot/vmlinuz
    INITRD /boot/initramfs.img
    APPEND quiet loglevel=3 console=tty0 console=ttyS0,115200 slab_nomerge init_on_alloc=1 init_on_free=1 page_alloc.shuffle=1 pti=on vsyscall=none debugfs=off
EOF

xorriso -as mkisofs \
    -o "$OUT/aegis-os.iso" \
    -isohybrid-mbr "$ISOHDPFX_BIN" \
    -c boot/isolinux/boot.cat \
    -b boot/isolinux/isolinux.bin \
    -no-emul-boot -boot-load-size 4 -boot-info-table \
    -J -R -V "AEGIS_OS" "$ISO" 2>/dev/null

python3 /src/scripts/make_vhd.py "$OUT/aegis-os.iso" "$OUT/aegis-os.vhd"

VMLINUZ_MB=$(awk "BEGIN{printf \"%.2f\", $(stat -c%s "$ISO/boot/vmlinuz")/1048576}")
INITRD_MB=$(awk "BEGIN{printf \"%.2f\", $(stat -c%s "$ISO/boot/initramfs.img")/1048576}")
SQUASH_MB=$(awk "BEGIN{printf \"%.2f\", $(stat -c%s "$ISO/aegis/rootfs.squashfs")/1048576}")
ISO_MB=$(awk "BEGIN{printf \"%.2f\", $(stat -c%s "$OUT/aegis-os.iso")/1048576}")
VHD_MB=$(awk "BEGIN{printf \"%.2f\", $(stat -c%s "$OUT/aegis-os.vhd")/1048576}")

cat > "$OUT/build-report.txt" << EOF
======================================================
  AegisOS v1.0 (Linux $KVER x86_64) Build Report
======================================================
Installed APK Packages : $PKG_COUNT
vmlinuz (Kernel)       : ${VMLINUZ_MB} MiB
initramfs.img          : ${INITRD_MB} MiB
rootfs.squashfs (zstd) : ${SQUASH_MB} MiB
Bootable Hybrid ISO    : ${ISO_MB} MiB (/out/aegis-os.iso)
Fixed VHD (Hyper-V/VB) : ${VHD_MB} MiB (/out/aegis-os.vhd)
Security Controls      : RO-SquashFS, hidepid=2, noexec /tmp,
                         nftables default-deny, bwrap sandbox,
                         kptr/dmesg/bpf/yama/KASLR/PTI/slab_nomerge
======================================================
EOF
cat "$OUT/build-report.txt"
