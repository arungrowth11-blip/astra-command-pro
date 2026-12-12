import math, shutil, struct, zlib
from pathlib import Path

def dseg(px, py, ax, ay, bx, by):
    vx, vy = bx - ax, by - ay
    t = max(0.0, min(1.0, ((px - ax) * vx + (py - ay) * vy) / (vx * vx + vy * vy)))
    return math.hypot(px - (ax + t * vx), py - (ay + t * vy))

def make_png(sz):
    rows = bytearray()
    for y in range(sz):
        rows.append(0)
        v = (y + 0.5) / sz * 2.0 - 1.0
        for x in range(sz):
            u = (x + 0.5) / sz * 2.0 - 1.0
            r = math.hypot(u, v)
            glow = max(0.0, 1.0 - r * 0.95)
            cr, cg, cb = 10 + 14 * glow, 10 + 24 * glow, 16 + 44 * glow
            ring = abs(r - 0.80)
            if ring < 0.055:
                a = max(0.0, 1.0 - ring / 0.055)
                t = (u + 1.0) * 0.5
                cr = cr * (1 - a) + (124 * (1 - t)) * a
                cg = cg * (1 - a) + (77 * (1 - t) + 229 * t) * a
                cb = cb * (1 - a) + 255 * a
            d_a = min(
                dseg(u, v, -0.40, 0.44, 0.0, -0.48),
                dseg(u, v, 0.0, -0.48, 0.40, 0.44),
                dseg(u, v, -0.21, 0.14, 0.21, 0.14),
            )
            if d_a < 0.105:
                a = max(0.0, min(1.0, (0.105 - d_a) / 0.025))
                cr, cg, cb = cr * (1 - a), cg * (1 - a) + 229 * a, cb * (1 - a) + 255 * a
            rows.extend((int(cr), int(cg), int(cb)))
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)
    ihdr = struct.pack(">IIBBBBB", sz, sz, 8, 2, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(rows), 9)) + chunk(b"IEND", b"")

res = Path("android/app/src/main/res")
anydpi = res / "mipmap-anydpi-v26"
if anydpi.exists():
    shutil.rmtree(anydpi)
for folder, sz in [("mipmap-mdpi", 48), ("mipmap-hdpi", 72), ("mipmap-xhdpi", 96), ("mipmap-xxhdpi", 144), ("mipmap-xxxhdpi", 192)]:
    d = res / folder
    d.mkdir(parents=True, exist_ok=True)
    (d / "ic_launcher.png").write_bytes(make_png(sz))
print("ICONS_GENERATED_OK")
