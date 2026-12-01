"""يجهّز صور المتجر بعد الالتقاط:
- يضبط كل لقطة على 1080×1920 (9:16)
- يصنع الصورة المميزة 1024×500 من الأيقونة واسم التطبيق
الاستخدام: python tools/store_images.py <مجلد اللقطات الخام> <مجلد الناتج>
"""
import glob
import os
import sys

from PIL import Image, ImageDraw, ImageFont, features

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FONT = os.path.join(ROOT, "assets/fonts/NotoSansArabic.ttf")
ICON = os.path.join(ROOT, "store/play/icon_512.png")
W, H = 1080, 1920


def fit_9x16(src, dst):
    im = Image.open(src).convert("RGB")
    im = im.resize((W, round(im.height * W / im.width)), Image.LANCZOS)
    if im.height >= H:
        im = im.crop((0, 0, W, H))  # نحتفظ بالجزء العلوي (العنوان والمحتوى)
    else:
        bg = Image.new("RGB", (W, H), im.getpixel((W // 2, im.height - 1)))
        bg.paste(im, (0, 0))
        im = bg
    im.save(dst, optimize=True)


def bold(size):
    f = ImageFont.truetype(FONT, size)
    try:
        f.set_variation_by_name("ExtraBold")
    except Exception:
        pass
    return f


def text(d, xy, s, font, fill, anchor="ra"):
    kw = {"direction": "rtl", "language": "ar"} if features.check("raqm") else {}
    d.text(xy, s, font=font, fill=fill, anchor=anchor, **kw)


def feature_graphic(dst):
    fw, fh = 1024, 500
    img = Image.new("RGB", (fw, fh))
    px = img.load()
    a, b, c = (142, 0, 0), (198, 40, 40), (255, 112, 67)
    for y in range(fh):
        for x in range(fw):
            t = (x / fw * 0.75 + y / fh * 0.25)
            if t < 0.45:
                k = t / 0.45
                col = tuple(int(a[i] + (b[i] - a[i]) * k) for i in range(3))
            else:
                k = (t - 0.45) / 0.55
                col = tuple(int(b[i] + (c[i] - b[i]) * k) for i in range(3))
            px[x, y] = col
    d = ImageDraw.Draw(img)
    icon = Image.open(ICON).convert("RGBA").resize((300, 300), Image.LANCZOS)
    mask = Image.new("L", icon.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, 299, 299), radius=70, fill=255)
    img.paste(icon, (70, 100), mask)
    text(d, (964, 120), "قارئ الملفات", bold(84), "white")
    text(d, (964, 250), "اقرأ ووقّع وعدّل كل ملفاتك، مجانًا وبلا إعلانات", ImageFont.truetype(FONT, 27), (255, 240, 236))
    chips, f = ["PDF", "وورد", "إكسل", "باوربوينت"], bold(24)
    x = 964
    for ch in chips:
        w = d.textlength(ch, font=f) + 36
        bgc = img.getpixel((int(x - w / 2), 345))
        fill = tuple(min(255, int(v + (255 - v) * 0.22)) for v in bgc)
        d.rounded_rectangle((x - w, 320, x, 370), radius=25, fill=fill)
        text(d, (x - 18, 326), ch, f, "white")
        x -= w + 12
    img.save(dst, optimize=True)


def main():
    raw, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    shots = sorted(glob.glob(os.path.join(raw, "*.png")))
    if not shots:
        sys.exit("::error::No screenshots were captured")
    for i, p in enumerate(shots, 1):
        fit_9x16(p, os.path.join(out, f"screenshot_{i}.png"))
        print("ok", os.path.basename(p), "->", f"screenshot_{i}.png")
    feature_graphic(os.path.join(out, "feature_graphic_1024x500.png"))
    Image.open(ICON).convert("RGB").resize((512, 512)).save(os.path.join(out, "icon_512.png"))
    print("raqm:", features.check("raqm"))


if __name__ == "__main__":
    main()
