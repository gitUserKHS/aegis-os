#!/usr/bin/env python3
"""
Convert a bootable isohybrid ISO into a Microsoft Fixed VHD image with valid
512-byte 'conectix' footer for Windows 11 Hyper-V (Gen 1) and VirtualBox.
"""
import os
import struct
import sys
import uuid


def build_vhd_footer(disk_bytes: int) -> bytes:
    total_sectors = disk_bytes // 512
    heads = 16
    spt = 63
    cyl = min(65535, total_sectors // (heads * spt))

    raw = bytearray(512)
    struct.pack_into(
        ">8sIIQI4sI4sQQHBBII16sB",
        raw, 0,
        b"conectix",
        2,                      # features
        0x00010000,             # format version
        0xFFFFFFFFFFFFFFFF,     # data offset (fixed VHD)
        0,                      # timestamp
        b"aegs",                # creator app
        0x00010000,             # creator version
        b"Wi2k",                # creator host OS
        disk_bytes,             # original size
        disk_bytes,             # current size
        cyl, heads, spt,        # CHS geometry
        2,                      # disk type: Fixed
        0,                      # checksum placeholder
        uuid.uuid4().bytes,     # unique ID
        0,                      # saved state
    )
    chk = (~sum(raw)) & 0xFFFFFFFF
    struct.pack_into(">I", raw, 64, chk)
    return bytes(raw)


def main():
    if len(sys.argv) != 3:
        sys.exit("Usage: make_vhd.py <input.iso> <output.vhd>")
    iso_path, vhd_path = sys.argv[1], sys.argv[2]
    iso_size = os.path.getsize(iso_path)
    # Pad to exact 1 MiB multiple (minimum 16 MiB)
    mib = 1048576
    disk_bytes = max(16 * mib, ((iso_size + mib - 1) // mib) * mib)
    pad_bytes = disk_bytes - iso_size
    footer = build_vhd_footer(disk_bytes)

    with open(iso_path, "rb") as src, open(vhd_path, "wb") as dst:
        while True:
            buf = src.read(mib)
            if not buf:
                break
            dst.write(buf)
        remaining = pad_bytes
        zeros = b"\x00" * mib
        while remaining >= mib:
            dst.write(zeros)
            remaining -= mib
        if remaining > 0:
            dst.write(b"\x00" * remaining)
        dst.write(footer)

    print(f"[make_vhd] Wrote {vhd_path} ({os.path.getsize(vhd_path)/mib:.2f} MiB, disk={disk_bytes/mib:.0f} MiB)")


if __name__ == "__main__":
    main()
