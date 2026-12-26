"""Generates the Lumareel app icon for Windows and macOS from one vector-like drawing.

Run with Python + Pillow: python tool/generate_icon.py
"""
from pathlib import Path
import math

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
SIZE = 1024


def lerp(a, b, t):
    return int(round(a + (b - a) * t))


def rounded_mask(size, inset, radius):
    mask = Image.new("L", (size, size), 0)
    d = ImageDraw.Draw(mask)
    d.rounded_rectangle([inset, inset, size - inset - 1, size - inset - 1], radius=radius, fill=255)
    return mask


def make_icon():
    # Rounded dark tile with a subtle vertical gradient.
    top = (24, 36, 31)
    bottom = (6, 10, 9)
    gradient = Image.new("RGBA", (SIZE, SIZE))
    px = gradient.load()
    for y in range(SIZE):
        t = y / (SIZE - 1)
        color = (lerp(top[0], bottom[0], t), lerp(top[1], bottom[1], t), lerp(top[2], bottom[2], t), 255)
        for x in range(SIZE):
            px[x, y] = color
    tile = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    mask = rounded_mask(SIZE, 56, 232)
    tile.paste(gradient, (0, 0), mask)

    draw = ImageDraw.Draw(tile)

    # Soft lime glow behind the play mark.
    glow = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse([292, 292, 732, 732], fill=(212, 255, 106, 52))
    glow = glow.filter(ImageFilter.GaussianBlur(110))
    tile = Image.alpha_composite(tile, glow)
    draw = ImageDraw.Draw(tile)

    # Thin warm ring, open on the right like a reel / spotlight.
    ring = (216, 209, 184, 220)
    cx = cy = SIZE / 2
    radius = 348
    box = [cx - radius, cy - radius, cx + radius, cy + radius]
    draw.arc(box, start=38, end=322, fill=ring, width=36)
    for angle in (38, 322):
        rad = math.radians(angle)
        ex = cx + radius * math.cos(rad)
        ey = cy + radius * math.sin(rad)
        draw.ellipse([ex - 18, ey - 18, ex + 18, ey + 18], fill=ring)

    # Lime play triangle with softly rounded corners.
    lime = (212, 255, 106, 255)
    points = [(424, 360), (424, 664), (694, 512)]
    draw.polygon(points, fill=lime)
    for i in range(3):
        x1, y1 = points[i]
        x2, y2 = points[(i + 1) % 3]
        draw.line([(x1, y1), (x2, y2)], fill=lime, width=54)
        draw.ellipse([x1 - 27, y1 - 27, x1 + 27, y1 + 27], fill=lime)

    # Hairline border to keep edges crisp on light backgrounds.
    draw.rounded_rectangle([56, 56, SIZE - 57, SIZE - 57], radius=232, outline=(48, 66, 56, 235), width=10)
    return tile


def main():
    icon = make_icon()
    assets = ROOT / "assets" / "icon"
    assets.mkdir(parents=True, exist_ok=True)
    master = assets / "lumareel_icon.png"
    icon.save(master, format="PNG")
    icon.resize((64, 64), Image.LANCZOS).save(assets / "tray_icon.png", format="PNG")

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
