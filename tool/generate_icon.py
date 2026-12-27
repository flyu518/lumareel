"""Generates the Lumareel app icon and tray icon from one vector-like drawing.

Run with Python + Pillow: python tool/generate_icon.py

Palette: soft Tencent-style light blue (instead of the previous neon lime).
The full app icon keeps the open-reel ring + play mark; the tray icon is a
simplified, high-contrast blue tile with a bold white play mark so it stays
legible at the 16-20 px size used by the Windows system tray.
"""
from pathlib import Path
import math

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
SIZE = 1024

# Soft light-blue palette. Kept in one place so app icon, tray icon and any
# preview share the same brand colours.
TOP_BLUE = (123, 200, 255)
BOTTOM_BLUE = (55, 139, 240)
DEEP_BLUE = (27, 96, 186)
WHITE = (250, 253, 255, 255)


def lerp(a, b, t):
    return int(round(a + (b - a) * t))


def rounded_mask(size, inset, radius):
    mask = Image.new("L", (size, size), 0)
    d = ImageDraw.Draw(mask)
    d.rounded_rectangle([inset, inset, size - inset - 1, size - inset - 1], radius=radius, fill=255)
    return mask


def blue_gradient(size, inset, radius, top, bottom):
    """Vertical blue gradient clipped to a rounded square."""
    gradient = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    px = gradient.load()
    for y in range(size):
        t = y / (size - 1)
        color = (lerp(top[0], bottom[0], t), lerp(top[1], bottom[1], t), lerp(top[2], bottom[2], t), 255)
        for x in range(size):
            px[x, y] = color
    tile = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    mask = rounded_mask(size, inset, radius)
    tile.paste(gradient, (0, 0), mask)
    return tile


def draw_play(draw, scale, points, radius, fill, shadow=False):
    """Rounded play triangle defined in 1024-space, scaled to the target size."""
    pts = [(x * scale, y * scale) for x, y in points]
    r = radius * scale
    if shadow:
        # A soft deep-blue offset silhouette gives the white mark some depth.
        for dx, dy in ((0, 16), (0, 8), (4, 12), (-4, 12)):
            offset = [(x + dx * scale, y + dy * scale) for x, y in pts]
            draw.polygon(offset, fill=(DEEP_BLUE[0], DEEP_BLUE[1], DEEP_BLUE[2], 64))
    draw.polygon(pts, fill=fill)
    for i in range(3):
        x1, y1 = pts[i]
        x2, y2 = pts[(i + 1) % 3]
        draw.line([(x1, y1), (x2, y2)], fill=fill, width=int(r * 2))
        draw.ellipse([x1 - r, y1 - r, x1 + r, y1 + r], fill=fill)


def make_icon():
    # Rounded light-blue tile with a soft vertical gradient and a faint sheen.
    tile = blue_gradient(SIZE, 56, 232, TOP_BLUE, BOTTOM_BLUE)
    sheen = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    sd = ImageDraw.Draw(sheen)
    sd.ellipse([120, -260, 900, 420], fill=(255, 255, 255, 46))
    sheen = sheen.filter(ImageFilter.GaussianBlur(120))
    tile = Image.alpha_composite(tile, sheen)

    draw = ImageDraw.Draw(tile)
    # Soft white glow behind the play mark.
    glow = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse([300, 300, 724, 724], fill=(255, 255, 255, 52))
    glow = glow.filter(ImageFilter.GaussianBlur(105))
    tile = Image.alpha_composite(tile, glow)
    draw = ImageDraw.Draw(tile)

    # Open white ring: the "reel / spotlight" motif from the original mark.
    ring = (247, 252, 255, 238)
    cx = cy = SIZE / 2
    radius = 348
    box = [cx - radius, cy - radius, cx + radius, cy + radius]
    draw.arc(box, start=38, end=322, fill=ring, width=38)
    for angle in (38, 322):
        rad = math.radians(angle)
        ex = cx + radius * math.cos(rad)
        ey = cy + radius * math.sin(rad)
        draw.ellipse([ex - 23, ey - 23, ex + 23, ey + 23], fill=ring)

    # White rounded play triangle.
    draw_play(draw, 1.0, [(424, 360), (424, 664), (694, 512)], 28, WHITE, shadow=True)

    # Hairline border to keep edges crisp on light backgrounds.
    draw.rounded_rectangle([56, 56, SIZE - 57, SIZE - 57], radius=232, outline=(236, 247, 255, 120), width=10)
    return tile


def make_tray_icon(size=256):
    """Simplified tray mark: blue rounded tile + bold white play, no fine ring.

    Drawn at 256 px so the rounded corners and play triangle stay crisp after
    Windows scales it down to 16-20 px in the notification area.
    """
    tile = blue_gradient(size, 6, 58, TOP_BLUE, BOTTOM_BLUE)
    sheen = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    sd = ImageDraw.Draw(sheen)
    sd.ellipse([-40, -80, 260, 120], fill=(255, 255, 255, 42))
    sheen = sheen.filter(ImageFilter.GaussianBlur(28))
    tile = Image.alpha_composite(tile, sheen)
    draw = ImageDraw.Draw(tile)
    scale = size / 256.0
    draw_play(draw, scale, [(94, 70), (94, 186), (188, 128)], 11, WHITE)
    draw.rounded_rectangle([6, 6, size - 7, size - 7], radius=58, outline=(235, 247, 255, 95), width=max(2, int(5 * scale)))
    return tile


def main():
    icon = make_icon()
    assets = ROOT / "assets" / "icon"
    assets.mkdir(parents=True, exist_ok=True)
    master = assets / "lumareel_icon.png"
    icon.save(master, format="PNG")
    tray = make_tray_icon(256).resize((64, 64), Image.LANCZOS)
    tray.save(assets / "tray_icon.png", format="PNG")

    ico = ROOT / "windows" / "runner" / "resources" / "app_icon.ico"
    icon.save(ico, format="ICO", sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])

    mac = ROOT / "macos" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
    if mac.exists():
        for size in (16, 32, 64, 128, 256, 512, 1024):
            icon.resize((size, size), Image.LANCZOS).save(mac / f"app_icon_{size}.png", format="PNG")

    print(f"icon written: {master}")
    print(f"tray icon written: {assets / 'tray_icon.png'}")
    print(f"ico written: {ico}")
    print("macOS icons updated" if mac.exists() else "macOS iconset not found; skipped")


if __name__ == "__main__":
    main()
