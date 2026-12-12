"""EcoSafar Drive icons from the EcoSafar wordmark only (no symbols), as the owner asked.

    python3 tool/make_drive_icons.py

Writes android_res_drive/ (copied over android_res/ by tool/patch_android.py, so EcoSafar Admin
keeps its own icons) and assets/brand/wordmark.png.
"""
import os

from PIL import Image, ImageDraw, ImageFont

GREEN = (106, 191, 0, 255)
BLUE = (0, 181, 226, 255)
WHITE = (255, 255, 255, 255)
BG_TOP = (14, 36, 48)
BG_BOT = (7, 14, 19)
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'android_res_drive')
FONT = os.path.join(ROOT, 'assets', 'fonts', 'DMSerifDisplay-Regular.ttf')
SS = 4


def text_img(parts, height, stacked=False, mono=False):
    """parts = [(text, colour)]; returns an RGBA image whose text is `height` px tall (cap to baseline)."""
    f = ImageFont.truetype(FONT, height * SS)
    lines = [[p] for p in parts] if stacked else [parts]
    imgs = []
    for line in lines:
        w = sum(f.getbbox(t)[2] for t, _ in line) + 4 * SS
        a, d = f.getmetrics()
        im = Image.new('RGBA', (w, a + d), (0, 0, 0, 0))
        dr = ImageDraw.Draw(im)
        x = 0
        for t, c in line:
            dr.text((x, 0), t, font=f, fill=WHITE if mono else c)
            x += f.getlength(t)
        imgs.append(im.crop(im.getbbox()))
    gap = int(height * SS * 0.12)
    W = max(i.width for i in imgs)
    H = sum(i.height for i in imgs) + gap * (len(imgs) - 1)
    out = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    y = 0
    for i in imgs:
        out.paste(i, ((W - i.width) // 2, y), i)
        y += i.height + gap
    return out


def fit(img, box_w, box_h, canvas):
    s = min(box_w / img.width, box_h / img.height)
    im = img.resize((max(1, int(img.width * s)), max(1, int(img.height * s))), Image.LANCZOS)
    out = Image.new('RGBA', (canvas, canvas), (0, 0, 0, 0))
    out.paste(im, ((canvas - im.width) // 2, (canvas - im.height) // 2), im)
    return out


def rounded_bg(size):
    s = size * SS
    grad = Image.new('RGBA', (s, s))
    gd = ImageDraw.Draw(grad)
    for y in range(s):
        t = y / s
        gd.line([(0, y), (s, y)], fill=tuple(int(BG_TOP[i] + (BG_BOT[i] - BG_TOP[i]) * t) for i in range(3)) + (255,))
    mask = Image.new('L', (s, s), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, s - 1, s - 1], int(s * 0.22), fill=255)
    bg = Image.new('RGBA', (s, s), (0, 0, 0, 0))
    bg.paste(grad, (0, 0), mask)
    return bg.resize((size, size), Image.LANCZOS)


def save(img, *parts):
    p = os.path.join(OUT, *parts)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    img.save(p)


def main():
    word = [('Eco', GREEN), ('Safar', BLUE)]
    stacked = text_img(word, 200, stacked=True)
    stacked_mono = text_img(word, 200, stacked=True, mono=True)
    line = text_img(word, 200)
    for name, px in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)]:
        icon = rounded_bg(px)
        w = fit(stacked, px * 0.74, px * 0.70, px)
        icon.alpha_composite(w)
        save(icon, 'mipmap-' + name, 'ic_launcher.png')
        ad = int(px * 108 / 48)  # adaptive layer: 108 dp, safe circle 66 dp
        save(fit(stacked, ad * 0.50, ad * 0.48, ad), 'mipmap-' + name, 'ic_launcher_foreground.png')
        save(fit(stacked_mono, ad * 0.50, ad * 0.48, ad), 'mipmap-' + name, 'ic_launcher_monochrome.png')
    # splash: Android 12+ shows it inside a circle, older phones centred on the dark background
    save(fit(line, 480 * 0.60, 480 * 0.30, 480), 'drawable-xxhdpi', 'splash_logo.png')
    os.makedirs(os.path.join(ROOT, 'assets', 'brand'), exist_ok=True)
    wm = line.resize((line.width * 400 // line.height, 400), Image.LANCZOS)
    wm.save(os.path.join(ROOT, 'assets', 'brand', 'wordmark.png'))
    preview = Image.new('RGBA', (900, 300), (7, 14, 19, 255))
    for i, (n, px) in enumerate([('xxxhdpi', 192)]):
        preview.alpha_composite(Image.open(os.path.join(OUT, 'mipmap-' + n, 'ic_launcher.png')), (40, 54))
    preview.alpha_composite(fit(line, 560, 160, 620).crop((0, 230, 620, 390)), (260, 70))
    preview.save('/tmp/drive_icon_preview.png')
    print('Drive icons written to', OUT)


if __name__ == '__main__':
    main()
