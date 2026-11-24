"""Frames landscape footage in a 1080x1920 Short: the footage across the full width, a blurred copy
of it filling the rest, a hook at the top and a footer at the bottom. Used for footage that isn't
from Frontlines' recorder (Outer Rim Racers, the Trismeg Launcher, the finished trailer).

    python art_src/shorts/frame_vertical.py spec.json

spec.json:
  out          the mp4 to write
  hook         the top text ("\\n" for line breaks); footer: the bottom text
  font, hook_size, footer_size, footer_color [r, g, b]
  fade_out     seconds of picture and sound fade at the end (default 0.5)
  segments     [{"src": video, "from": s, "to": s, "pixel": true, "crop": [x, y, w, h]}] played in order; "pixel" scales
               by a whole number with nearest neighbour (sharp pixel art)
"""
import json, os, subprocess, sys, tempfile
from PIL import Image, ImageDraw, ImageFont

W, H = 1080, 1920


def text_layer(spec, path):
    im = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    def block(text, size, cy, fill, band):
        f = ImageFont.truetype(spec["font"], size)
        sw = max(3, size // 14)
        while True:
            l, t, r, b = d.multiline_textbbox((0, 0), text, font=f, stroke_width=sw, align="center")
            if r - l <= W * 0.92 or size < 20:
                break
            size = int(size * 0.92)
            f = ImageFont.truetype(spec["font"], size)
            sw = max(3, size // 14)
        if band:
            bh = (b - t) + 70
            d.rectangle([0, cy - bh / 2, W, cy + bh / 2], fill=(0, 0, 0, int(255 * band)))
        d.multiline_text((W / 2 - (r - l) / 2 - l, cy - (b - t) / 2 - t), text, font=f, fill=fill,
                         stroke_width=sw, stroke_fill=(0, 0, 0, 255), align="center")
    block(spec["hook"], spec.get("hook_size", 92), spec.get("hook_y", 0.13) * H, (255, 255, 255, 255), 0.55)
    if spec.get("footer"):
        block(spec["footer"], spec.get("footer_size", 52), spec.get("footer_y", 0.86) * H,
              tuple(spec.get("footer_color", [255, 214, 120])) + (255,), 0)
    im.save(path)


def main():
    spec = json.load(open(sys.argv[1]))
    tmp = tempfile.mkdtemp()
    layer = os.path.join(tmp, "text.png")
    text_layer(spec, layer)
    args, parts = ["ffmpeg", "-y", "-v", "error"], []
    for i, s in enumerate(spec["segments"]):
        args += ["-ss", str(s["from"]), "-to", str(s["to"]), "-i", s["src"]]
        crop = ",crop={2}:{3}:{0}:{1}".format(*s["crop"]) if s.get("crop") else ""
        if s.get("pixel"):  # the biggest whole-number scale that fits the width
            fg = f"[f{i}]scale=w='trunc({W}/iw)*iw':h=-2:flags=neighbor[fg{i}];"
        else:
            fg = f"[f{i}]scale={W}:-2:flags=lanczos[fg{i}];"
        parts.append(
            f"[{i}:v]fps=60{crop},split[b{i}][f{i}];"
            f"[b{i}]scale={W}:{H}:force_original_aspect_ratio=increase,crop={W}:{H},boxblur=24:2,eq=brightness=-0.18[bg{i}];"
            + fg +
            f"[bg{i}][fg{i}]overlay=(W-w)/2:(H-h)/2+{spec.get('shift', 40)},setsar=1[v{i}];"
            f"[{i}:a]aresample=48000,aformat=channel_layouts=stereo[a{i}];")
    n = len(spec["segments"])
    args += ["-loop", "1", "-i", layer]
    total = sum(s["to"] - s["from"] for s in spec["segments"])
    fo = float(spec.get("fade_out", 0.5))
    graph = "".join(parts) + "".join(f"[v{i}][a{i}]" for i in range(n)) + f"concat=n={n}:v=1:a=1[cv][ca];" \
        f"[cv][{n}:v]overlay=0:0:shortest=1,fade=t=out:st={total - fo:.3f}:d={fo:.3f}[ov];" \
        f"[ca]afade=t=out:st={total - fo:.3f}:d={fo:.3f}[oa]"
    os.makedirs(os.path.dirname(spec["out"]) or ".", exist_ok=True)
    args += ["-filter_complex", graph, "-map", "[ov]", "-map", "[oa]", "-t", f"{total:.3f}",
             "-c:v", "libx264", "-preset", "slow", "-crf", "16", "-pix_fmt", "yuv420p", "-r", "60",
             "-c:a", "aac", "-b:a", "256k", "-movflags", "+faststart", spec["out"]]
    subprocess.run(args, check=True)
    print("wrote", spec["out"])


if __name__ == "__main__":
    main()
