"""Generates the EcoSafar app icon, splash images and brand mark.

Usage:  python3 tool/make_icons.py            (placeholder mark: ring + bolt)
        python3 tool/make_icons.py logo.png   (use the real EcoSafar logo)

Writes Android resources to android_res/ (copied into the Android project by
tool/patch_android.py) and the in-app mark to assets/brand/mark.png.
"""
import math
import os
import sys

from PIL import Image, ImageDraw, ImageFilter

GREEN = (106, 191, 0)
BLUE = (0, 181, 226)
BG = (10, 19, 24)
BG2 = (14, 36, 48)
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, 'android_res')
SS = 4  # supersampling

BOLT = [(0.53, 0.16), (0.66, 0.16), (0.55, 0.44), (0.68, 0.44), (0.42, 0.86), (0.49, 0.55), (0.36, 0.55)]


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def mark(size, ring_r, ring_w, bolt_box, mono=False, glow=True):
    """Ring (blue->green gradient, gap at the bottom) with a bolt inside. Transparent background."""
    s = size * SS
    img = Image.new('RGBA', (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    cx = cy = s / 2
    r = ring_r * s
    w = ring_w * s
    start, sweep = 135.0, 270.0
    steps = 360
    for k in range(steps):
        a0 = start + sweep * k / steps
        a1 = start + sweep * (k + 1.5) / steps
        col = (255, 255, 255) if mono else lerp(BLUE, GREEN, k / steps)
        d.arc([cx - r, cy - r, cx + r, cy + r], a0, a1, fill=col + (255,), width=int(w))
    # round caps
    for ang, col in ((start, BLUE), (start + sweep, GREEN)):
        a = math.radians(ang)
        rc = r - w / 2  # PIL draws the stroke inside the box, so its centre line is at r - w/2
        px, py = cx + rc * math.cos(a), cy + rc * math.sin(a)
        rr = w / 2
        c = (255, 255, 255) if mono else col
        d.ellipse([px - rr, py - rr, px + rr, py + rr], fill=c + (255,))
    # bolt
    bx0, by0, bw = bolt_box
    pts = [((bx0 + x * bw) * s, (by0 + y * bw) * s) for x, y in BOLT]
    if glow and not mono:
        g = Image.new('RGBA', (s, s), (0, 0, 0, 0))
        ImageDraw.Draw(g).polygon(pts, fill=GREEN + (200,))
        g = g.filter(ImageFilter.GaussianBlur(s * 0.03))
        img = Image.alpha_composite(img, g)
        d = ImageDraw.Draw(img)
    d.polygon(pts, fill=(255, 255, 255, 255))
    return img.resize((size, size), Image.LANCZOS)


def logo_mark(path, size, fill):
    """Fit the real logo into a square of `size`, taking `fill` of the width."""
    src = Image.open(path).convert('RGBA')
    bbox = src.getbbox()
    if bbox:
        src = src.crop(bbox)
    w = int(size * fill)
    h = int(src.height * w / src.width)
    if h > size * fill:
        h = int(size * fill)
        w = int(src.width * h / src.height)
    src = src.resize((w, h), Image.LANCZOS)
    out = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    out.paste(src, ((size - w) // 2, (size - h) // 2), src)
    return out


def rounded_bg(size, radius):
    s = size * SS
    bg = Image.new('RGBA', (s, s), (0, 0, 0, 0))
    grad = Image.new('RGBA', (s, s))
    gd = ImageDraw.Draw(grad)
    for y in range(s):
        gd.line([(0, y), (s, y)], fill=lerp(BG2, BG, y / s) + (255,))
    mask = Image.new('L', (s, s), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, s - 1, s - 1], radius * s, fill=255)
    bg.paste(grad, (0, 0), mask)
    return bg.resize((size, size), Image.LANCZOS)


def save(img, *parts):
    p = os.path.join(RES, *parts)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    img.save(p, optimize=True)


def main():
    logo = sys.argv[1] if len(sys.argv) > 1 else None
    dens = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}

    def fg(px, mono=False):
        if logo and not mono:
            return logo_mark(logo, px, 0.58)
        return mark(px, 0.25, 0.055, (0.32, 0.30, 0.40), mono=mono)

    for name, k in dens.items():
        leg = int(48 * k)
        icon = rounded_bg(leg, 0.22)
        m = logo_mark(logo, leg, 0.78) if logo else mark(leg, 0.36, 0.075, (0.24, 0.22, 0.56))
        icon = Image.alpha_composite(icon, m)
        save(icon, 'mipmap-' + name, 'ic_launcher.png')
        ad = int(108 * k)
        save(fg(ad), 'mipmap-' + name, 'ic_launcher_foreground.png')
        save(fg(ad, mono=True), 'mipmap-' + name, 'ic_launcher_monochrome.png')
    # splash bitmap for Android < 12 (about 160 dp on xxhdpi)
    splash = logo_mark(logo, 480, 0.9) if logo else mark(480, 0.36, 0.07, (0.24, 0.22, 0.56))
    save(splash, 'drawable-xxhdpi', 'splash_logo.png')
    os.makedirs(os.path.join(ROOT, 'assets', 'brand'), exist_ok=True)
    big = logo_mark(logo, 1024, 0.95) if logo else mark(1024, 0.40, 0.07, (0.22, 0.20, 0.60))
    big.save(os.path.join(ROOT, 'assets', 'brand', 'mark.png'), optimize=True)
    print('Icons written to', RES)


if __name__ == '__main__':
    main()
