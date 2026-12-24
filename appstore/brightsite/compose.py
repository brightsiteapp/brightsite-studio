"""Puts app screens into captioned App Store images. Usage: compose.py <folder of screens> <out folder>"""
import sys
from PIL import Image, ImageDraw, ImageFont, ImageFilter
src, out = sys.argv[1:3]
SHOTS = [("1","1-website","A website you’ll love.","Designed for your business by real people."),
 ("2","2-services","Seven simple steps.","Tell us what you do. We build the rest."),
 ("3","3-photos","Drop in your photos.","Your logo, your work, your style."),
 ("4","4-chat","Chat to your designer.","Ask for changes any time."),
 ("1b","5-live","Go live with one tap.","Switch your website on or off."),
 ("5","6-visitors","See who’s visiting.","Visitors, calls and messages at a glance.")]
F = "/System/Library/Fonts/Avenir Next.ttc"
W, H = 1206, 2622
def font(size, idx): return ImageFont.truetype(F, size, index=idx)
def fit(text, size, idx, w):
    while font(size, idx).getlength(text) > w: size -= 2
    return font(size, idx)
for name, file, head, sub in SHOTS:
    bg = Image.new("RGB", (W, H)); d = ImageDraw.Draw(bg)
    for y in range(H):
        t = y / H; d.line([(0, y), (W, y)], fill=tuple(int(a + (b - a) * t) for a, b in zip((91, 155, 255), (37, 99, 235))))
    glow = Image.new("RGBA", (W, H)); ImageDraw.Draw(glow).ellipse((-300, -500, 900, 700), fill=(255, 255, 255, 38))
    bg.paste(glow.filter(ImageFilter.GaussianBlur(160)), (0, 0), glow.filter(ImageFilter.GaussianBlur(160)))
    d = ImageDraw.Draw(bg)
    d.text((W / 2, 196), head, font=fit(head, 104, 8, W - 110), fill="white", anchor="mm")
    d.text((W / 2, 300), sub, font=fit(sub, 50, 2, W - 130), fill=(234, 242, 255), anchor="mm")
    s = Image.open(f"{src}/{name}.png").convert("RGB"); pw = 1000; ph = int(s.height * pw / s.width); s = s.resize((pw, ph), Image.LANCZOS)
    sd = ImageDraw.Draw(s); ink = (23, 32, 38); y = 52
    sd.text((112, y), "09:41", font=font(44, 2), fill=ink, anchor="lm")
    for i in range(4): sd.rounded_rectangle((772 + i * 14, y + 14 - 8 * (i + 1), 781 + i * 14, y + 16), 3, fill=ink)
    for r, w in ((26, 6), (16, 6)): sd.arc((862 - r, y + 13 - r, 862 + r, y + 13 + r), 225, 315, fill=ink, width=w)
    sd.pieslice((853, y + 5, 871, y + 23), 225, 315, fill=ink)
    sd.rounded_rectangle((900, y - 13, 952, y + 14), 8, outline=ink, width=3); sd.rounded_rectangle((905, y - 8, 947, y + 9), 4, fill=ink); sd.rounded_rectangle((955, y - 5, 959, y + 6), 2, fill=ink)
    x, top, b, rad = (W - pw) // 2, 400, 16, 120
    ph = min(ph, H - top + 200)
    sh = Image.new("RGBA", (W, H)); ImageDraw.Draw(sh).rounded_rectangle((x - b, top - b + 30, x + pw + b, top + ph + b + 30), rad + b, fill=(8, 25, 80, 110)); sh = sh.filter(ImageFilter.GaussianBlur(45)); bg.paste(sh, (0, 0), sh)
    ImageDraw.Draw(bg).rounded_rectangle((x - b, top - b, x + pw + b, top + ph + b), rad + b, fill="white")
    big = Image.new("L", (pw * 2, ph * 2)); ImageDraw.Draw(big).rounded_rectangle((0, 0, pw * 2 - 1, ph * 2 - 1), rad * 2, fill=255)
    bg.paste(s.crop((0, 0, pw, ph)), (x, top), big.resize((pw, ph), Image.LANCZOS))
    bg.save(f"{out}/{file}.png")
