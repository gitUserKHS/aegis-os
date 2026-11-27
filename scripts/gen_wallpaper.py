#!/usr/bin/env python3
"""
Generate a sleek 1280x720 dark slate AegisOS desktop wallpaper PNG using pure stdlib.
"""
import math
import os
import struct
import sys
import zlib


def make_png(path: str, w: int = 1280, h: int = 720):
    os.makedirs(os.path.dirname(path), exist_ok=True)

    # Subtle radial glow centered right-of-center where Aegis shield sits
    cx, cy = 890.0, 350.0
    rows = []

    for y in range(h):
        row = bytearray(1 + w * 3)
        row[0] = 0  # PNG filter type 0
        t_y = y / (h - 1)
        base_r = 9 + 11 * t_y
        base_g = 15 + 14 * t_y
        base_b = 30 + 28 * t_y
        is_hline = (y % 48 == 0)

        for x in range(w):
            dx = (x - cx) / 420.0
            dy = (y - cy) / 300.0
            dist2 = dx * dx + dy * dy
            glow = math.exp(-dist2 * 1.8)

            r = base_r + 18.0 * glow
            g = base_g + 42.0 * glow
            b = base_b + 88.0 * glow

            if is_hline or (x % 48 == 0):
                r += 4.0
                g += 7.0
                b += 14.0

            # Geometric Aegis Shield outline at (cx, cy)
            sx = abs(x - cx)
            sy = y - cy
            if -120 <= sy <= 135:
                if sy < 15:
                    edge = 96.0
                else:
                    edge = 96.0 * max(0.0, 1.0 - ((sy - 15.0) / 120.0) ** 1.15)
                in_shield = sx <= edge
                on_border = in_shield and (abs(sx - edge) < 2.2 or (-120 <= sy <= -117))
                if on_border:
                    r, g, b = 56.0, 189.0, 248.0
                elif in_shield:
                    # Subtle inner shield sheen + diagonal facet
                    r += 8.0 if x < cx else 3.0
                    g += 18.0 if x < cx else 9.0
                    b += 34.0 if x < cx else 18.0

            idx = 1 + x * 3
            row[idx] = max(0, min(255, int(r)))
            row[idx + 1] = max(0, min(255, int(g)))
            row[idx + 2] = max(0, min(255, int(b)))

        rows.append(bytes(row))

    raw = b"".join(rows)

    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    png = (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(raw, 6))
        + chunk(b"IEND", b"")
    )
    with open(path, "wb") as f:
        f.write(png)
    print(f"[gen_wallpaper] Wrote {path} ({w}x{h}, {len(png)} bytes)")


def write_png(path: str, w: int, h: int, rows: list):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    raw = b"".join(rows)

    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    png = (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(raw, 6))
        + chunk(b"IEND", b"")
    )
    with open(path, "wb") as f:
        f.write(png)


def make_launcher_icons(pixmaps_dir: str):
    icons = {
        "aegis-center.png":  ((37, 99, 235),  (56, 189, 248), "shield"),
        "aegis-term.png":    ((15, 118, 110), (52, 211, 153), "term"),
        "aegis-browser.png": ((2, 132, 199),  (125, 211, 252), "globe"),
        "aegis-files.png":   ((217, 119, 6),  (253, 224, 71), "folder"),
        "aegis-editor.png":  ((124, 58, 237), (196, 181, 253), "edit"),
    }
    w = h = 24
    for name, (bg, fg, kind) in icons.items():
        rows = []
        for y in range(h):
            row = bytearray(1 + w * 3)
            for x in range(w):
                border = (x == 0 or y == 0 or x == w - 1 or y == h - 1)
                c = (148, 163, 184) if border else bg
                if kind == "shield" and 6 <= x <= 17 and 5 <= y <= 18 and abs(x - 11.5) <= (7 if y < 12 else (19 - y)):
                    c = fg if (abs(x - 11.5) > 4.5 or y in (5, 6)) else bg
                elif kind == "term" and ((y in (8, 15) and 6 <= x <= 11) or (y == 16 and 12 <= x <= 17)):
                    c = fg
                elif kind == "globe" and 3.5 <= math.hypot(x - 11.5, y - 11.5) <= 6.2:
                    c = fg
                elif kind == "folder" and ((7 <= y <= 17 and 5 <= x <= 18) or (5 <= y <= 7 and 5 <= x <= 11)):
                    c = fg if (y in (7, 17) or x in (5, 18)) else bg
                elif kind == "edit" and 6 <= x <= 17 and y in (7, 11, 15):
                    c = fg
                idx = 1 + x * 3
                row[idx], row[idx + 1], row[idx + 2] = c
            rows.append(bytes(row))
        write_png(os.path.join(pixmaps_dir, name), w, h, rows)


if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else "/work/rootfs/usr/share/aegis/wallpaper.png"
    make_png(out)
    pix_dir = os.path.join(os.path.dirname(os.path.dirname(out)), "pixmaps")
    make_launcher_icons(pix_dir)
    print(f"[gen_wallpaper] Wrote 5 launcher icons to {pix_dir}")
