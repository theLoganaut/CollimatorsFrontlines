"""Narration reels: 1080x1920 Shorts built from the game's art (enemy sprites on their location's
backdrop, event art, the War Room), each card timed so Logan can read a script over it. The music sits
low (-14 dB by default) so a voice goes on top. Run from the repo root:

    python art_src/shorts/reel.py art_src/shorts/<week>/<name>.reel.json

reel.json:
  out, hook (the title at the top, "\\n" for lines), music (wav), music_in (s), music_gain_db (-14)
  cards: [
    {"dur": 3.5, "bg": "assets/backgrounds/shipyard_regular.png",
     "sprite": "assets/enemies/kettle.png", "frames": 1,   # frames > 1: a horizontal animation strip
     "sprite2": "assets/enemies/anchor_p2_anim.png", "frames2": 12,   # optional: a second sprite, "before -> after"
     "image": "assets/events/minefield.png",   # instead of a sprite: a full picture, slowly zooming
     "name": "KETTLE", "line": "Slugs Heat onto you", "tag": "SHIPYARD"}]
"""
import json, math, os, subprocess, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

W, H, FPS = 1080, 1920, 30
FONT = "assets/fonts/VT323-Scaled.ttf"
CYAN = (140, 255, 245)


def font(size):
    return ImageFont.truetype(FONT, size)


def cover(im, w, h):
    k = max(w / im.width, h / im.height)
    im = im.resize((math.ceil(im.width * k), math.ceil(im.height * k)), Image.NEAREST)
    x, y = (im.width - w) // 2, (im.height - h) // 2
    return im.crop((x, y, x + w, y + h))


def outlined(d, xy, text, f, fill=(255, 255, 255), sw=None, anchor="mm"):
    sw = sw or max(3, f.size // 14)
    d.multiline_text(xy, text, font=f, fill=fill, stroke_width=sw, stroke_fill=(0, 0, 0), anchor=anchor, align="center")


def fit_font(d, text, size, maxw):
    while size > 20:
        f = font(size)
        l, t, r, b = d.multiline_textbbox((0, 0), text, font=f, stroke_width=max(3, size // 14), align="center")
        if r - l <= maxw:
            return f
        size = int(size * 0.92)
    return font(size)


class Card:
    def __init__(self, c):
        self.c = c
        self.dur = float(c["dur"])
        self.bg = None
        if c.get("bg"):
            bg = cover(Image.open(c["bg"]).convert("RGB"), W, H)
            bg = bg.filter(ImageFilter.GaussianBlur(3))
            self.bg = Image.blend(bg, Image.new("RGB", (W, H), (0, 0, 0)), 0.45)
        self.image = Image.open(c["image"]).convert("RGB") if c.get("image") else None
        self.sprites = []
        for key, fk in (("sprite", "frames"), ("sprite2", "frames2")):
            if c.get(key):
                strip = Image.open(c[key]).convert("RGBA")
                n = int(c.get(fk, 1))
                fw = strip.width // n
                self.sprites.append([strip.crop((i * fw, 0, (i + 1) * fw, strip.height)) for i in range(n)])

    def frame(self, u):
        c = self.c
        if self.image is not None:  # a picture across the width, slowly zooming in, over a blurred copy of itself
            if not hasattr(self, "image_bg"):
                bg = cover(self.image, W, H).filter(ImageFilter.GaussianBlur(18))
                self.image_bg = Image.blend(bg, Image.new("RGB", (W, H), (0, 0, 0)), 0.5)
            base = self.image_bg.copy().convert("RGBA")
            z = 1.0 + 0.06 * u / self.dur
            iw = int(W * 0.96 * z)
            ih = int(self.image.height * iw / self.image.width)
            if ih > H * 0.5:  # a tall picture: fit by height instead
                ih = int(H * 0.5 * z)
                iw = int(self.image.width * ih / self.image.height)
            pic = self.image.resize((iw, ih), Image.NEAREST)
            base.paste(pic, ((W - iw) // 2, int(H * 0.5 - ih / 2)))
        else:
            base = (self.bg or Image.new("RGB", (W, H), (8, 12, 16))).copy().convert("RGBA")
        d = ImageDraw.Draw(base)
        # the sprite(s): slam in, then a slow bob
        n = len(self.sprites)
        for i, frames in enumerate(self.sprites):
            t_in = 0.0 if i == 0 else float(c.get("second_at", 1.6))
            v = u - t_in
            if v < 0:
                continue
            fr = frames[int(v * float(c.get("anim_fps", 10))) % len(frames)]
            scale = (6 if n == 1 else 3.4) * float(c.get("scale", 1.0))
            s = scale * (1.0 + 0.25 * max(0.0, 1 - v / 0.18))  # slam
            sp = fr.resize((int(fr.width * s), int(fr.height * s)), Image.NEAREST)
            if v < 0.12:
                sp.putalpha(sp.getchannel("A").point(lambda a: int(a * v / 0.12)))
            cx = W / 2 if n == 1 else (W * (0.28 if i == 0 else 0.72))
            cy = H * 0.53 + 10 * math.sin(v * 2.2)
            base.alpha_composite(sp, (int(cx - sp.width / 2), int(cy - sp.height / 2)))
        if n == 2 and u > float(c.get("second_at", 1.6)):
            outlined(d, (W / 2, H * 0.53), ">", font(140), CYAN)
        # tag, name and line
        if c.get("tag"):
            outlined(d, (W / 2, H * 0.25), c["tag"], font(56), CYAN)
        if c.get("name"):
            a = min(1.0, u / 0.25)
            f = fit_font(d, c["name"], 130, W * 0.9)
            outlined(d, (W / 2, H * 0.76 + 30 * (1 - a)), c["name"], f, (255, 220, 120))
        if c.get("line"):
            f = fit_font(d, c["line"], 72, W * 0.9)
            outlined(d, (W / 2, H * 0.84), c["line"], f)
        return base


def main():
    spec = json.load(open(sys.argv[1]))
    cards = [Card(c) for c in spec["cards"]]
    total = sum(c.dur for c in cards)
    # the hook band
    hook = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    hd = ImageDraw.Draw(hook)
    f = fit_font(hd, spec["hook"], 110, W * 0.92)
    l, t, r, b = hd.multiline_textbbox((W / 2, H * 0.12), spec["hook"], font=f, anchor="mm", align="center",
                                       stroke_width=max(3, f.size // 14))
    hd.rectangle([0, t - 30, W, b + 30], fill=(0, 0, 0, 140))
    outlined(hd, (W / 2, H * 0.12), spec["hook"], f)
    out = spec["out"]
    os.makedirs(os.path.dirname(out), exist_ok=True)
    gain = float(spec.get("music_gain_db", -14))
    fo = 0.8
    cmd = ["ffmpeg", "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
           "-ss", str(spec.get("music_in", 0)), "-t", f"{total:.3f}", "-i", spec["music"],
           "-map", "0:v", "-map", "1:a", "-af", f"volume={gain}dB,afade=t=in:d=0.4,afade=t=out:st={total - fo:.3f}:d={fo}",
           "-c:v", "libx264", "-preset", "slow", "-crf", "16", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "256k",
           "-movflags", "+faststart", "-shortest", out]
    enc = subprocess.Popen(cmd, stdin=subprocess.PIPE)
    prev, at = None, 0.0
    marks = []
    for card in cards:
        marks.append((at, card.c.get("name") or card.c.get("line", "")))
        for i in range(int(round(card.dur * FPS))):
            u = i / FPS
            im = card.frame(u)
            if prev is not None and u < 0.15:  # a quick flash between cards
                w = 1 - u / 0.15
                im = Image.blend(im.convert("RGB"), Image.new("RGB", (W, H), (255, 255, 255)), 0.6 * w).convert("RGBA")
            im.alpha_composite(hook)
            enc.stdin.write(np.asarray(im.convert("RGB")).tobytes())
        prev, at = card, at + card.dur
    enc.stdin.close()
    enc.wait()
    print("wrote", out, f"({total:.1f} s)")
    for t, name in marks:
        print(f"  {int(t // 60)}:{t % 60:04.1f}  {name}")


if __name__ == "__main__":
    main()
