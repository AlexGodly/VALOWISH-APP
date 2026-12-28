#!/usr/bin/env python3
"""VALOWISH 41.0: every app icon, in one place. A mark is two layers of path data
on a 128 grid; a variant is the colours it comes in. This file writes:

  app_icons.py dart            lib/src/data/app_icon_marks.dart (drawn in the app)
  app_icons.py png DIR [SIZE]  one picture per icon (the website, for Discord)
  app_icons.py sheet FILE      all of them on one picture

and tool/prepare_platforms.py uses it for the phone icons.
"""
import math
import pathlib
import re
import sys

# (id, name, group, layer A, layer B)
MARKS = [
    ("insignia", "Insignia", "VALOWISH",
     "M9 23 H32 L51 93 L40 106 Z M96 23 H119 L88 106 L77 93 Z", "M44 42 H58 L66.5 79 L59 99 Z M70 42 H84 L69 99 L61.5 79 Z"),
    ("monogram", "Monogram", "VALOWISH",
     "M20 12 L64 45 L108 12 H80 L64 24 L48 12 Z", "M8 28 L36 49 V77 L64 56 L92 77 V49 L120 28 V95 L92 116 L64 95 L36 116 L8 95 Z"),
    ("comet", "Comet", "VALOWISH",
     "M52 58 A18 18 0 1 1 82.728 70.728 C63 90.456 36 103 8 108 C37 92 52 74 52 58 Z",
     "M11.377 83.153 A56 56 0 1 1 44.847 116.623 C82 94 98 76 98 58 A28 28 0 0 0 42 58 C42 76 27 84 11.377 83.153 Z"),
    ("aperture", "Aperture", "VALOWISH",
     "M8 56 V32 L32 8 H62 C53 23 67 56 8 56 Z M120 72 V96 L96 120 H66 C75 105 61 72 120 72 Z",
     "M72 8 H96 L120 32 V62 C105 53 72 67 72 8 Z M56 120 H32 L8 96 V66 C23 75 56 61 56 120 Z"),
    ("eye", "Tracking eye", "VALOWISH",
     "M8 96 V72 A56 56 0 0 1 64 16 H120 L96 40 H64 A32 32 0 0 0 32 72 Z M120 32 V56 A56 56 0 0 1 64 112 H8 L32 88 H64 A32 32 0 0 0 96 56 Z",
     "M49 64 A15 15 0 1 1 79 64 A15 15 0 1 1 49 64 Z"),
    ("swift", "Swift", "VALOWISH",
     "M14 8 Q70 8 90 42 L54 60 Q34 58 14 8 Z", "M6 96 L86 56 Q108 45 122 68 L104 72 Q94 96 66 96 L18 120 L38 96 Z"),
    ("climb", "Climb", "VALOWISH",
     "M8 96 L26 24 H108 L84 48 H63 L57 72 H32 Z", "M120 32 L102 104 H20 L44 80 H65 L71 56 H96 Z"),
    # Clean ones.
    ("line", "Line", "Minimal", "M58 18 A6 6 0 1 1 70 18 A6 6 0 1 1 58 18 Z", "M10 34 H21 L41 92 L59 42 H69 L87 92 L107 34 H118 L92 108 H82 L64 57 L46 108 H36 Z"),
    ("kite", "Kite", "Minimal", "M64 8 L104 52 H64 Z M64 120 L24 52 H64 Z", "M60 8 V48 H24 Z M68 56 H104 L68 116 Z"),
    ("dot", "Dot", "Minimal", "M50 44 A14 14 0 1 1 78 44 A14 14 0 1 1 50 44 Z", "M14 24 H38 L64 80 L90 24 H114 L74 112 H54 Z"),
    ("step", "Step", "Minimal", "M16 16 H56 L36 56 H16 Z M72 72 H112 V112 H52 Z", "M72 16 H112 V56 H52 Z M16 72 H56 L36 112 H16 Z"),
    ("ring", "Ring", "Minimal", "M64 34 L88 64 L64 94 L40 64 Z", "M8 64 A56 56 0 1 1 120 64 A56 56 0 1 1 8 64 Z M22 64 A42 42 0 1 0 106 64 A42 42 0 1 0 22 64 Z"),
    # Rich ones.
    ("shard", "Shard", "Premium", "M60 6 L22 50 L60 122 Z M24 46 L56 8 L14 30 Z", "M68 6 L106 50 L68 122 Z M104 46 L72 8 L114 30 Z"),
    ("crown", "Crown", "Premium", "M12 40 L38 64 L64 18 L90 64 L116 40 L106 92 H22 Z", "M22 100 H106 V114 H22 Z"),
    ("prism", "Prism", "Premium", "M64 58 L82 90 H46 Z", "M64 10 L120 108 H8 Z M64 38 L32 95 H96 Z"),
    ("hex", "Vault", "Premium", "M40 46 H54 L64 68 L74 46 H88 L64 94 Z", "M64 6 L114 35 V93 L64 122 L14 93 V35 Z M64 22 L28 43 V85 L64 106 L100 85 V43 Z"),
    ("blade", "Blade", "Premium", "M10 16 H40 L70 98 L58 116 Z", "M118 16 H88 L66 76 L74 104 L80 110 Z"),
    # With a theme.
    ("scope", "Scope", "Thematic", "M64 48 L80 64 L64 80 L48 64 Z",
     "M58 6 H70 V38 L64 44 L58 38 Z M58 122 H70 V90 L64 84 L58 90 Z M6 58 V70 H38 L44 64 L38 58 Z M122 58 V70 H90 L84 64 L90 58 Z M26 26 L46 24 L36 34 L24 46 Z M102 26 L82 24 L92 34 L104 46 Z M26 102 L46 104 L36 94 L24 82 Z M102 102 L82 104 L92 94 L104 82 Z"),
    ("cards", "Cards", "Thematic", "M50 22 L112 34 L98 116 L36 104 Z M73 50 L87 73 L66 88 L57 66 Z", "M16 30 L44 14 L46 18 L30 100 Z"),
    ("night", "Night Market", "Thematic", "M92 14 L98 32 L116 38 L98 44 L92 62 L86 44 L68 38 L86 32 Z", "M60 14 A52 52 0 1 0 114 78 A44 44 0 0 1 60 14 Z"),
    ("bolt", "Bolt", "Thematic", "M78 6 L22 70 H56 L46 122 L106 52 H70 Z", "M100 8 L88 36 L112 36 Z M28 120 L40 92 L16 92 Z"),
    ("flame", "Flame", "Thematic", "M66 6 C74 34 106 46 106 80 A42 42 0 0 1 22 80 C22 62 34 52 40 38 C46 52 52 54 56 54 C62 38 60 22 66 6 Z",
     "M66 66 C72 78 84 84 84 98 A20 18 0 0 1 44 98 C44 88 50 84 52 76 C56 82 60 82 62 80 C64 76 64 72 66 66 Z"),
    ("claw", "Claw", "Thematic", "M84 8 L110 6 L74 120 L64 122 Z", "M46 10 L70 8 L42 112 L34 114 Z M14 20 L34 18 L16 96 L10 98 Z"),
    ("orbit", "Orbit", "Thematic", "M40 64 A24 24 0 1 1 88 64 A24 24 0 1 1 40 64 Z",
     "M6 88 A64 23 -22.5 1 1 122 40 A64 23 -22.5 1 1 6 88 Z M17.5 83.3 A51 12 -22.5 1 0 110.5 44.7 A51 12 -22.5 1 0 17.5 83.3 Z"),
]

# (id, name, layer A (top, bottom), layer B (top, bottom), tile (top, bottom))
VARIANTS = [
    ("theme", "Theme", ("#FF5A66", "#E63443"), ("#F4EFE7", "#D9D2C6"), ("#18222C", "#0B1015")),
    ("classic", "Classic", ("#FF4655", "#FF4655"), ("#0F1923", "#0F1923"), ("#F6F1E9", "#E4DCCF")),
    ("coral", "Coral", ("#FF6B76", "#F03546"), ("#FF6B76", "#F03546"), ("#1A0D11", "#0A0506")),
    ("inverse", "Inverse", ("#FFFFFF", "#FFE3E5"), ("#3A0A10", "#25060A"), ("#FF5663", "#DE2C3C")),
    ("gold", "Gold", ("#FFF0C2", "#E3A62F"), ("#D99A2B", "#8A5A12"), ("#1B150B", "#080603")),
    ("violet", "Violet", ("#FF8AD8", "#C04BFF"), ("#9C7BFF", "#5B35E0"), ("#1B1136", "#0A0618")),
    ("ocean", "Ocean", ("#7CF5E6", "#1FB6D9"), ("#3E9BFF", "#1C56C9"), ("#0B2036", "#040C18")),
    ("mono", "Mono", ("#FFFFFF", "#E6E6E6"), ("#9A9FA6", "#6C7178"), ("#161616", "#000000")),
    # "Theme" on the app's other themes. Not picked by hand, so they have no name.
    ("theme_valorant", "", ("#FF5A66", "#E63443"), ("#F4EFE7", "#D9D2C6"), ("#21384C", "#0F1923")),
    ("theme_dark", "", ("#FF5A66", "#E63443"), ("#F7F7F7", "#D6D6D6"), ("#1C1C1C", "#000000")),
    ("theme_light", "", ("#F04455", "#D42436"), ("#232A33", "#11161C"), ("#FFFFFF", "#E9ECF0")),
]
DEFAULT = ("insignia", "coral")


def every(variants=None):
    """Every icon but the one the app has always had, which keeps its own files."""
    return [(m, v) for m in MARKS for v in VARIANTS if (m[0], v[0]) != DEFAULT and (variants is None or v[0] in variants)]


def flat(path, step=48):
    """The path as a list of closed polygons."""
    t = re.findall(r"[MLHVCQAZ]|-?\d+(?:\.\d+)?", path)
    out, cur, i, x, y, cmd = [], [], 0, 0.0, 0.0, ""
    def num():
        nonlocal i
        i += 1
        return float(t[i - 1])
    while i < len(t):
        if t[i].isalpha():
            cmd = t[i]
            i += 1
            if cmd == "Z":
                if cur:
                    out.append(cur)
                cur = []
                continue
        if cmd == "M":
            if cur:
                out.append(cur)
            x, y = num(), num()
            cur, cmd = [(x, y)], "L"
        elif cmd == "L":
            x, y = num(), num()
            cur.append((x, y))
        elif cmd == "H":
            x = num()
            cur.append((x, y))
        elif cmd == "V":
            y = num()
            cur.append((x, y))
        elif cmd in "CQ":
            p = [(x, y)] + [(num(), num()) for _ in range(3 if cmd == "C" else 2)]
            for k in range(1, step + 1):
                q, u = p, k / step
                while len(q) > 1:
                    q = [((1 - u) * a[0] + u * b[0], (1 - u) * a[1] + u * b[1]) for a, b in zip(q, q[1:])]
                cur.append(q[0])
            x, y = p[-1]
        elif cmd == "A":
            rx, ry, rot, big, sweep, ex, ey = num(), num(), math.radians(num()), int(num()), int(num()), num(), num()
            c, s = math.cos(rot), math.sin(rot)
            dx, dy = (x - ex) / 2, (y - ey) / 2
            x1, y1 = c * dx + s * dy, -s * dx + c * dy
            k = x1 * x1 / (rx * rx) + y1 * y1 / (ry * ry)
            if k > 1:
                rx, ry = rx * math.sqrt(k), ry * math.sqrt(k)
            n = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
            f = math.sqrt(max(0, n / (rx * rx * y1 * y1 + ry * ry * x1 * x1))) * (-1 if big == sweep else 1)
            cx1, cy1 = f * rx * y1 / ry, -f * ry * x1 / rx
            cx, cy = c * cx1 - s * cy1 + (x + ex) / 2, s * cx1 + c * cy1 + (y + ey) / 2
            a0 = math.atan2((y1 - cy1) / ry, (x1 - cx1) / rx)
            a1 = math.atan2((-y1 - cy1) / ry, (-x1 - cx1) / rx)
            if sweep and a1 < a0:
                a1 += 2 * math.pi
            if not sweep and a1 > a0:
                a1 -= 2 * math.pi
            for j in range(1, step + 1):
                a = a0 + (a1 - a0) * j / step
                cur.append((cx + rx * math.cos(a) * c - ry * math.sin(a) * s, cy + rx * math.cos(a) * s + ry * math.sin(a) * c))
            x, y = ex, ey
    if cur:
        out.append(cur)
    return out


def rgb(h):
    return tuple(int(h[k:k + 2], 16) for k in (1, 3, 5))


def picture(mark, variant, size, tile="square", scale=0.62):
    """One icon. tile: 'square', 'round' (rounded corners) or '' (the mark alone)."""
    from PIL import Image, ImageChops, ImageDraw
    big = size * 4 if size <= 512 else size * 2
    def grad(pair):
        a, b = rgb(pair[0]), rgb(pair[1])
        g = Image.new("RGB", (1, 256))
        for y in range(256):
            g.putpixel((0, y), tuple(round(a[k] + (b[k] - a[k]) * y / 255) for k in range(3)))
        return g.resize((size, size), Image.Resampling.BILINEAR)
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    if tile:
        m = Image.new("L", (big, big), 0 if tile == "round" else 255)
        if tile == "round":
            ImageDraw.Draw(m).rounded_rectangle((0, 0, big - 1, big - 1), radius=big * 0.22, fill=255)
        out.paste(grad(variant[4]), (0, 0), m.resize((size, size), Image.Resampling.LANCZOS))
    k = big * scale / 128
    off = big * (1 - scale) / 2
    for path, pair in ((mark[4], variant[3]), (mark[3], variant[2])):
        m = Image.new("L", (big, big), 0)
        for poly in flat(path):
            one = Image.new("L", (big, big), 0)
            ImageDraw.Draw(one).polygon([(off + px * k, off + py * k) for px, py in poly], fill=255)
            m = ImageChops.difference(m, one)
        layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        layer.paste(grad(pair), (0, 0), m.resize((size, size), Image.Resampling.LANCZOS))
        out = Image.alpha_composite(out, layer)
    return out


def dart():
    q = lambda h: "0xFF" + h[1:]
    l = ["// Written by tool/app_icons.py: change the icons there, not here.", "",
         "/// (id, name, group, layer A, layer B) on a 128 grid.", "const kIconMarks = <(String, String, String, String, String)>["]
    l += [f"  ('{a}', '{b}', '{c}', '{d}', '{e}')," for a, b, c, d, e in MARKS]
    l += ["];", "", "/// (id, name, layer A top and bottom, layer B, tile).", "const kIconVariants = <(String, String, int, int, int, int, int, int)>["]
    l += [f"  ('{a}', '{b}', {q(c[0])}, {q(c[1])}, {q(d[0])}, {q(d[1])}, {q(e[0])}, {q(e[1])})," for a, b, c, d, e in VARIANTS]
    return "\n".join(l + ["];", ""])


def main():
    root = pathlib.Path(__file__).resolve().parent.parent
    what = sys.argv[1] if len(sys.argv) > 1 else ""
    if what == "dart":
        (root / "lib/src/data/app_icon_marks.dart").write_text(dart(), encoding="utf-8")
    elif what == "png":
        d = pathlib.Path(sys.argv[2])
        d.mkdir(parents=True, exist_ok=True)
        size = int(sys.argv[3]) if len(sys.argv) > 3 else 512
        for m, v in every():
            picture(m, v, size).convert("RGB").quantize(128).save(d / f"{m[0]}-{v[0]}.png", optimize=True)
    elif what == "sheet":
        from PIL import Image
        s, g = 96, 8
        o = Image.new("RGB", ((s + g) * len(MARKS) + g, (s + g) * len(VARIANTS) + g), (70, 78, 88))
        for x, m in enumerate(MARKS):
            for y, v in enumerate(VARIANTS):
                p = picture(m, v, s, "round")
                o.paste(p, (g + x * (s + g), g + y * (s + g)), p)
        o.save(sys.argv[2])
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
