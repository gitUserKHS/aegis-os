#!/usr/bin/env python3
"""
Prune Linux kernel modules to the exact transitive dependency closure required
for AegisOS (VM storage, display, USB/PS2 input, networking, zram, nftables).
Supports:
  prune_modules.py <rootfs> <kver>
  prune_modules.py --initramfs <src_rootfs> <dst_initramfs> <kver>
"""
import os
import shutil
import subprocess
import sys

INITRAMFS_SEEDS = {
    "cdrom", "sr_mod", "sd_mod", "scsi_mod", "scsi_common",
    "libata", "ata_piix", "ata_generic", "ahci", "libahci", "pata_acpi",
    "virtio", "virtio_ring", "virtio_pci", "virtio_pci_legacy_dev",
    "virtio_pci_modern_dev", "virtio_blk", "virtio_scsi",
    "hv_vmbus", "hv_storvsc",
    "isofs", "squashfs", "overlay", "ext4", "jbd2", "mbcache",
    "vfat", "fat", "nls_cp437", "nls_iso8859_1", "nls_utf8",
    "loop", "zstd_decompress", "xxhash", "lz4_decompress",
}

ROOTFS_SEEDS = INITRAMFS_SEEDS | {
    # Display / DRM / Framebuffer across QEMU, VirtualBox, Hyper-V, VMware
    "bochs", "bochs_drm", "virtio_gpu", "qxl", "vboxvideo", "hyperv_fb",
    "vmwgfx", "cirrus", "simpledrm", "drm", "drm_kms_helper", "drm_ttm_helper",
    "drm_vram_helper", "drm_shmem_helper", "ttm", "fb", "fbdev", "fbcon",
    "vesafb", "efifb", "sysfillrect", "syscopyarea", "sysimgblt", "fb_sys_fops",
    "bitblit", "softcursor",
    # Input & USB HID
    "usbhid", "hid", "hid_generic", "uhci_hcd", "ehci_hcd", "ehci_pci",
    "xhci_hcd", "xhci_pci", "psmouse", "atkbd", "evdev", "serio_raw",
    "hid_hyperv", "hyperv_keyboard",
    # Network
    "virtio_net", "e1000", "e1000e", "hv_netvsc", "af_packet", "ipv6", "unix",
    # Security (nftables) & Optimization (zram)
    "nf_tables", "nfnetlink", "nf_conntrack", "nf_defrag_ipv4", "nf_defrag_ipv6",
    "nft_ct", "nft_counter", "nft_reject", "nft_reject_inet",
    "nf_reject_ipv4", "nf_reject_ipv6", "x_tables",
    "zram", "zsmalloc", "zstd", "zstd_compress", "lz4_compress", "lzo_compress",
    "lzo_decompress", "lzo_rle", "libcrc32c", "crc32c_generic", "crc32c_intel",
}


def norm_mod_name(path: str) -> str:
    base = os.path.basename(path)
    for ext in (".ko.gz", ".ko.xz", ".ko.zst", ".ko"):
        if base.endswith(ext):
            base = base[: -len(ext)]
            break
    return base.replace("-", "_")


def load_deps(mod_dir: str):
    dep_file = os.path.join(mod_dir, "modules.dep")
    deps = {}
    name_to_rel = {}
    with open(dep_file, "r", encoding="utf-8", errors="ignore") as f:
        for line in f:
            line = line.strip()
            if not line or ":" not in line:
                continue
            target, rest = line.split(":", 1)
            target = target.strip()
            req = [r.strip() for r in rest.split() if r.strip()]
            deps[target] = req
            name_to_rel.setdefault(norm_mod_name(target), []).append(target)
    return deps, name_to_rel


def compute_closure(seeds: set, deps: dict, name_to_rel: dict) -> set:
    keep = set()
    stack = []
    for s in seeds:
        for rel in name_to_rel.get(s.replace("-", "_"), []):
            if rel not in keep:
                keep.add(rel)
                stack.append(rel)
    while stack:
        cur = stack.pop()
        for parent in deps.get(cur, []):
            if parent not in keep:
                keep.add(parent)
                stack.append(parent)
    return keep


def dir_bytes(path: str) -> int:
    total = 0
    for root, _, files in os.walk(path):
        for fn in files:
            try:
                total += os.path.getsize(os.path.join(root, fn))
            except OSError:
                pass
    return total


def prune_rootfs(rootfs: str, kver: str):
    mod_dir = os.path.join(rootfs, "lib", "modules", kver)
    before = dir_bytes(mod_dir)
    deps, name_to_rel = load_deps(mod_dir)
    keep = compute_closure(ROOTFS_SEEDS, deps, name_to_rel)

    removed = 0
    kept = 0
    kernel_sub = os.path.join(mod_dir, "kernel")
    for root, dirs, files in os.walk(kernel_sub, topdown=False):
        for fn in files:
            full = os.path.join(root, fn)
            rel = os.path.relpath(full, mod_dir).replace("\\", "/")
            if rel in keep:
                kept += 1
            else:
                os.remove(full)
                removed += 1
        for d in dirs:
            dp = os.path.join(root, d)
            try:
                if not os.listdir(dp):
                    os.rmdir(dp)
            except OSError:
                pass

    subprocess.run(["depmod", "-b", rootfs, kver], check=True)
    after = dir_bytes(mod_dir)
    print(
        f"[prune_modules] rootfs {kver}: kept={kept} removed={removed} "
        f"size {before/1048576:.2f} MB -> {after/1048576:.2f} MB"
    )


def populate_initramfs(src_rootfs: str, dst_initramfs: str, kver: str):
    src_mod = os.path.join(src_rootfs, "lib", "modules", kver)
    dst_mod = os.path.join(dst_initramfs, "lib", "modules", kver)
    os.makedirs(dst_mod, exist_ok=True)

    deps, name_to_rel = load_deps(src_mod)
    keep = compute_closure(INITRAMFS_SEEDS, deps, name_to_rel)

    copied = 0
    for rel in sorted(keep):
        src_f = os.path.join(src_mod, rel)
        dst_f = os.path.join(dst_mod, rel)
        if os.path.exists(src_f):
            os.makedirs(os.path.dirname(dst_f), exist_ok=True)
            shutil.copy2(src_f, dst_f)
            copied += 1

    for meta in ("modules.order", "modules.builtin", "modules.builtin.modinfo"):
        sm = os.path.join(src_mod, meta)
        if os.path.exists(sm):
            shutil.copy2(sm, os.path.join(dst_mod, meta))

    subprocess.run(["depmod", "-b", dst_initramfs, kver], check=True)
    after = dir_bytes(dst_mod)
    print(f"[prune_modules] initramfs {kver}: copied={copied} modules ({after/1048576:.2f} MB)")


if __name__ == "__main__":
    if len(sys.argv) == 5 and sys.argv[1] == "--initramfs":
        populate_initramfs(sys.argv[2], sys.argv[3], sys.argv[4])
    elif len(sys.argv) == 3:
        prune_rootfs(sys.argv[1], sys.argv[2])
    else:
        sys.exit("Usage: prune_modules.py <rootfs> <kver> | --initramfs <src> <dst> <kver>")
