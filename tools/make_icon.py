# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Zaiats Andrii
"""Render the launcher icon (radar ring + drone arrow) as PNG without external libraries.

Usage: python tools/make_icon.py [size] [out.png]
"""
import math, os, struct, sys, zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def png(path, w, h, px):
    raw = b"".join(b"\x00" + bytes(c for p in px[y * w:(y + 1) * w] for c in p) for y in range(h))
    chunk = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    data = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
    data += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(data)


def inside_tri(x, y, a, b, c):
    def s(p, q, r):
        return (p[0] - r[0]) * (q[1] - r[1]) - (q[0] - r[0]) * (p[1] - r[1])
    d1, d2, d3 = s((x, y), a, b), s((x, y), b, c), s((x, y), c, a)
    return not ((d1 < 0 or d2 < 0 or d3 < 0) and (d1 > 0 or d2 > 0 or d3 > 0))


def render(n):
    c = (n - 1) / 2
    R = n / 2 - 0.5
    # arrow pointing to upper-right (a drone on course)
    ang = math.radians(-45)
    def rot(px, py):
        return (c + px * math.cos(ang) - py * math.sin(ang), c + px * math.sin(ang) + py * math.cos(ang))
    tip, l, r, notch = rot(0, -0.30 * n), rot(-0.20 * n, 0.22 * n), rot(0.20 * n, 0.22 * n), rot(0, 0.10 * n)
    out = []
    for y in range(n):
        for x in range(n):
            acc = [0, 0, 0, 0]
            for sy in range(4):  # 4x4 supersampling
                for sx in range(4):
                    fx, fy = x + (sx + 0.5) / 4, y + (sy + 0.5) / 4
                    d = math.hypot(fx - c - 0.5, fy - c - 0.5)
                    col = None
                    if d <= R:
                        col = (12, 12, 16)
                        if abs(d - R * 0.86) < n * 0.035 or abs(d - R * 0.5) < n * 0.02:
                            col = (0, 160, 90)
                        p = (fx - 0.5, fy - 0.5)
                        if inside_tri(*p, tip, l, notch) or inside_tri(*p, tip, notch, r):
                            col = (255, 140, 0)
                    if col:
                        acc[0] += col[0]; acc[1] += col[1]; acc[2] += col[2]; acc[3] += 255
            k = acc[3] / 255 or 1
            out.append((int(acc[0] / k), int(acc[1] / k), int(acc[2] / k), acc[3] // 16))
    return out


if __name__ == "__main__":
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 65
    path = sys.argv[2] if len(sys.argv) > 2 else os.path.join(ROOT, "watch", "resources", "drawables", "launcher_icon.png")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    png(path, n, n, render(n))
    print(path)
