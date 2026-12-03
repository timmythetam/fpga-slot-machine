#!/usr/bin/env python3
"""Convert the slot-symbol artwork sheet into 32x32 RGB565 ROM files.

Pure standard library (no Pillow needed).

    python tools/convert_sprites.py                       # default paths
    python tools/convert_sprites.py --sheet my_sheet.png
    python tools/convert_sprites.py --boxes "10,20,300,310;...;..."   # manual crops
    python tools/convert_sprites.py --test-pattern sim/test_rom       # sim-only data

Steps
  1. Load assets/reference/slot_symbols_sheet.png (8-bit PNG, any colour type).
  2. If the image has no real transparency, remove the background: the
     colour found on the image border is flood-filled from the edges (so
     background-coloured pixels *inside* a symbol, e.g. highlights, stay).
  3. Find the three symbols: empty column gaps split the sheet into
     segments (rows are tried if the sheet is vertical); the three widest
     segments are used, left to right = cherry, heart, seven (--order).
  4. Crop each symbol to its opaque bounding box, fit it into 32x32 (with
     --margin px free) by nearest-neighbour sampling, centre it.
  5. Write assets/processed/<name>.png (RGBA), a magnified preview of the
     exact RGB565 data, and assets/rom/<name>_rgb565.mem
     (1024 lines, 4 hex digits, row-major).
     Transparent pixels are written as F81F (magenta key). A genuine F81F
     pixel in the art is changed to F81E so it stays visible.
"""
import argparse
import struct
import sys
import zlib
from collections import Counter, deque
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SIZE = 32
TRANSPARENT_KEY = 0xF81F
NAMES = ("cherry", "heart", "seven")


# --------------------------------------------------------------------------
# Minimal PNG reader / writer
# --------------------------------------------------------------------------
def read_png(path):
    """Return (width, height, pixels) with pixels as list of (r,g,b,a)."""
    data = Path(path).read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        sys.exit(f"{path}: not a PNG file")
    pos, idat, palette, trns = 8, b"", None, None
    while pos < len(data):
        length, ctype = struct.unpack(">I4s", data[pos:pos + 8])
        chunk = data[pos + 8:pos + 8 + length]
        pos += 12 + length
        if ctype == b"IHDR":
            w, h, depth, color, _, _, interlace = struct.unpack(">IIBBBBB", chunk)
        elif ctype == b"PLTE":
            palette = [tuple(chunk[i:i + 3]) for i in range(0, len(chunk), 3)]
        elif ctype == b"tRNS":
            trns = chunk
        elif ctype == b"IDAT":
            idat += chunk
        elif ctype == b"IEND":
            break
    if depth != 8:
        sys.exit(f"{path}: only 8-bit PNGs are supported (got {depth}-bit); re-save as 8-bit RGBA")
    if interlace:
        sys.exit(f"{path}: interlaced PNG not supported; re-save without interlacing")
    channels = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[color]
    raw = zlib.decompress(idat)
    stride = w * channels
    rows, prev, i = [], bytearray(stride), 0
    for _ in range(h):
        ftype, line = raw[i], bytearray(raw[i + 1:i + 1 + stride])
        i += 1 + stride
        for x in range(stride):
            a = line[x - channels] if x >= channels else 0
            b = prev[x]
            c = prev[x - channels] if x >= channels else 0
            if ftype == 1:
                line[x] = (line[x] + a) & 255
            elif ftype == 2:
                line[x] = (line[x] + b) & 255
            elif ftype == 3:
                line[x] = (line[x] + (a + b) // 2) & 255
            elif ftype == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pred = a if pa <= pb and pa <= pc else (b if pb <= pc else c)
                line[x] = (line[x] + pred) & 255
        rows.append(line)
        prev = line
    px = []
    for line in rows:
        for x in range(w):
            v = line[x * channels:(x + 1) * channels]
            if color == 0:
                px.append((v[0], v[0], v[0], 255))
            elif color == 4:
                px.append((v[0], v[0], v[0], v[1]))
            elif color == 2:
                px.append((v[0], v[1], v[2], 255))
            elif color == 6:
                px.append(tuple(v))
            else:  # palette
                r, g, b = palette[v[0]]
                a = trns[v[0]] if trns and v[0] < len(trns) else 255
                px.append((r, g, b, a))
    return w, h, px


def write_png(path, w, h, px):
    """Write RGBA pixels as an 8-bit RGBA PNG."""
    raw = b"".join(b"\x00" + bytes(c for p in px[y * w:(y + 1) * w] for c in p)
                   for y in range(h))

    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)

    Path(path).parent.mkdir(parents=True, exist_ok=True)
    Path(path).write_bytes(b"\x89PNG\r\n\x1a\n"
                           + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
                           + chunk(b"IDAT", zlib.compress(raw, 9))
                           + chunk(b"IEND", b""))


# --------------------------------------------------------------------------
# Processing
# --------------------------------------------------------------------------
def remove_background(w, h, px, tolerance):
    """Flood-fill the border colour to transparent if the image has no alpha."""
    if any(p[3] < 255 for p in px):
        print("  image has real transparency - background removal skipped")
        return px
    border = [px[x] for x in range(w)] + [px[(h - 1) * w + x] for x in range(w)] \
        + [px[y * w] for y in range(h)] + [px[y * w + w - 1] for y in range(h)]
    bg = Counter(p[:3] for p in border).most_common(1)[0][0]
    print(f"  no alpha channel - removing background colour {bg} (tolerance {tolerance})")

    def is_bg(p):
        return all(abs(p[i] - bg[i]) <= tolerance for i in range(3))

    out = list(px)
    seen = bytearray(w * h)
    q = deque()
    for x in range(w):
        q.extend([(x, 0), (x, h - 1)])
    for y in range(h):
        q.extend([(0, y), (w - 1, y)])
    while q:
        x, y = q.popleft()
        i = y * w + x
        if seen[i] or not is_bg(px[i]):
            continue
        seen[i] = 1
        out[i] = (0, 0, 0, 0)
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if 0 <= nx < w and 0 <= ny < h and not seen[ny * w + nx]:
                q.append((nx, ny))
    return out


def opaque(p):
    return p[3] >= 128


def segments(counts, min_gap):
    """Split a projection into runs of non-zero entries separated by >= min_gap zeros."""
    segs, start, gap = [], None, 0
    for i, c in enumerate(counts + [0] * min_gap):
        if c:
            if start is None:
                start = i
            gap, end = 0, i
        elif start is not None:
            gap += 1
            if gap >= min_gap:
                segs.append((start, end))
                start = None
    return segs


def find_symbols(w, h, px):
    cols = [sum(opaque(px[y * w + x]) for y in range(h)) for x in range(w)]
    rows = [sum(opaque(px[y * w + x]) for x in range(w)) for y in range(h)]
    gap = max(2, min(w, h) // 100)
    col_segs = segments(cols, gap)
    row_segs = segments(rows, gap)
    if len(col_segs) >= 3:
        segs = sorted(sorted(col_segs, key=lambda s: s[1] - s[0], reverse=True)[:3])
        boxes = [(x0, 0, x1, h - 1) for x0, x1 in segs]
    elif len(row_segs) >= 3:
        segs = sorted(sorted(row_segs, key=lambda s: s[1] - s[0], reverse=True)[:3])
        boxes = [(0, y0, w - 1, y1) for y0, y1 in segs]
    else:
        sys.exit("Could not find three separated symbols. Pass --boxes "
                 "\"x0,y0,x1,y1;x0,y0,x1,y1;x0,y0,x1,y1\" (cherry;heart;seven).")
    return [tight_box(w, px, b) for b in boxes]


def tight_box(w, px, box):
    x0, y0, x1, y1 = box
    xs = [x for y in range(y0, y1 + 1) for x in range(x0, x1 + 1) if opaque(px[y * w + x])]
    ys = [y for y in range(y0, y1 + 1) for x in range(x0, x1 + 1) if opaque(px[y * w + x])]
    if not xs:
        sys.exit(f"box {box} contains no visible pixels")
    return min(xs), min(ys), max(xs), max(ys)


def fit_32(w, px, box, margin):
    """Nearest-neighbour fit of the box into SIZE x SIZE, centred, aspect kept."""
    x0, y0, x1, y1 = box
    bw, bh = x1 - x0 + 1, y1 - y0 + 1
    inner = SIZE - 2 * margin
    scale = min(inner / bw, inner / bh)
    tw, th = max(1, round(bw * scale)), max(1, round(bh * scale))
    ox, oy = (SIZE - tw) // 2, (SIZE - th) // 2
    out = [(0, 0, 0, 0)] * (SIZE * SIZE)
    for ty in range(th):
        sy = y0 + min(bh - 1, int((ty + 0.5) * bh / th))
        for tx in range(tw):
            sx = x0 + min(bw - 1, int((tx + 0.5) * bw / tw))
            p = px[sy * w + sx]
            out[(oy + ty) * SIZE + ox + tx] = p if opaque(p) else (0, 0, 0, 0)
    return out


def to_rgb565(p):
    if not opaque(p):
        return TRANSPARENT_KEY
    v = ((p[0] >> 3) << 11) | ((p[1] >> 2) << 5) | (p[2] >> 3)
    return 0xF81E if v == TRANSPARENT_KEY else v


def from_rgb565(v):
    r, g, b = (v >> 11) & 31, (v >> 5) & 63, v & 31
    return (r << 3 | r >> 2, g << 2 | g >> 4, b << 3 | b >> 2, 255)


def write_outputs(name, sprite, processed_dir, rom_dir):
    words = [to_rgb565(p) for p in sprite]
    write_png(processed_dir / f"{name}.png", SIZE, SIZE, sprite)
    rom_dir.mkdir(parents=True, exist_ok=True)
    (rom_dir / f"{name}_rgb565.mem").write_text("".join(f"{v:04X}\n" for v in words))
    return words


def write_preview(path, all_words, zoom=8):
    """Exact RGB565 data magnified, on the cream reel background."""
    bg = from_rgb565(0xF77B)
    w = SIZE * zoom * len(all_words) + zoom * (len(all_words) - 1)
    h = SIZE * zoom
    px = [(16, 16, 32, 255)] * (w * h)
    for s, words in enumerate(all_words):
        base = s * (SIZE * zoom + zoom)
        for y in range(h):
            for x in range(SIZE * zoom):
                v = words[(y // zoom) * SIZE + x // zoom]
                px[y * w + base + x] = bg if v == TRANSPARENT_KEY else from_rgb565(v)
    write_png(path, w, h, px)


def test_pattern(out_dir):
    """Synthetic, clearly-not-artwork sprites for HDL simulation only."""
    shapes = {
        "cherry": ["....######......", "...#......#.....", "..#.............", "..#.............",
                   "..#.............", "...#......#.....", "....######......", "................"],
        "heart":  ["..#......#......", "..#......#......", "..#......#......", "..########......",
                   "..#......#......", "..#......#......", "..#......#......", "................"],
        "seven":  ["..########......", "........#.......", ".......#........", "......#.........",
                   ".....#..........", ".....#..........", ".....#..........", "................"],
    }
    colors = {"cherry": (220, 30, 30, 255), "heart": (230, 60, 120, 255), "seven": (255, 200, 0, 255)}
    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    for name, art in shapes.items():
        words = []
        for y in range(SIZE):
            for x in range(SIZE):
                on = art[y // 4][x // 2] == "#" if x < 32 else False
                words.append(to_rgb565(colors[name]) if on else TRANSPARENT_KEY)
        (out_dir / f"{name}_rgb565.mem").write_text("".join(f"{v:04X}\n" for v in words))
    print("wrote simulation test patterns to", out_dir)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--sheet", default=ROOT / "assets/reference/slot_symbols_sheet.png", type=Path)
    ap.add_argument("--processed", default=ROOT / "assets/processed", type=Path)
    ap.add_argument("--rom", default=ROOT / "assets/rom", type=Path)
    ap.add_argument("--boxes", help='manual crops "x0,y0,x1,y1;..." in cherry;heart;seven order')
    ap.add_argument("--order", default="cherry,heart,seven",
                    help="names of the detected symbols left-to-right (or top-to-bottom)")
    ap.add_argument("--tolerance", type=int, default=24, help="background colour tolerance")
    ap.add_argument("--margin", type=int, default=1, help="free pixels around each 32x32 sprite")
    ap.add_argument("--test-pattern", metavar="DIR", help="write synthetic sim-only ROMs and exit")
    args = ap.parse_args()

    if args.test_pattern:
        test_pattern(args.test_pattern)
        return
    if not args.sheet.exists():
        sys.exit(f"Artwork not found: {args.sheet}\n"
                 "Place the supplied slot_symbols_sheet.png there (no replacement art is generated).")

    print("loading", args.sheet)
    w, h, px = read_png(args.sheet)
    print(f"  {w}x{h}")
    px = remove_background(w, h, px, args.tolerance)

    if args.boxes:
        boxes = [tight_box(w, px, tuple(int(v) for v in b.split(","))) for b in args.boxes.split(";")]
        order = list(NAMES)
    else:
        boxes = find_symbols(w, h, px)
        order = [n.strip() for n in args.order.split(",")]
    if len(boxes) != 3 or sorted(order) != sorted(NAMES):
        sys.exit("need exactly three boxes and an order naming cherry, heart, seven")

    found = {}
    for name, box in zip(order, boxes):
        print(f"  {name:6s} crop {box}  ({box[2] - box[0] + 1}x{box[3] - box[1] + 1})")
        found[name] = fit_32(w, px, box, args.margin)

    all_words = []
    for name in NAMES:
        all_words.append(write_outputs(name, found[name], args.processed, args.rom))
        print(f"  wrote {args.processed / (name + '.png')} and {args.rom / (name + '_rgb565.mem')}")
    write_preview(args.processed / "preview_rgb565_x8.png", all_words)
    print("  wrote", args.processed / "preview_rgb565_x8.png", "(check this before building)")


if __name__ == "__main__":
    main()
