"""Steam achievement icons for Frontlines.

Every icon is drawn on a true 64x64 pixel grid (plate + emblem, hard edges, a 1 px dark
outline, top-left light / bottom-right shade), then scaled x4 nearest to the 256x256 Steam
asks for. The locked (unachieved) icon is the same picture in dimmed grayscale.

    python art_src/achievements/draw.py      -> out/achieved/<id>.jpg|png, out/locked/<id>.jpg|png, sheet.png

The plate's rim says the tier by the achievement's Chips: bronze (< 35), steel (35-50), gold (60+).
"""
import json
import math
import os

from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
OUT = os.path.join(HERE, "out")
N = 64
SCALE = 4


def C(h):
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), 255)


def mix(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3)) + (255,)


INK = C("0b0e13")
BG = C("0a0d12")
WHITE = C("f2f4f7")
STEEL = C("9aa6b8")
STEEL_D = C("5d6879")
RED = C("d3402a")
RED_L = C("ff6a4d")
ORANGE = C("e5622f")
GOLD = C("f5cc45")
GOLD_D = C("c08a22")
TEAL = C("3fc4b8")
BLUE = C("6f93bd")
ICE = C("bfefff")
PURPLE = C("a486e0")
GREEN = C("5fd38a")

TIERS = {
    "bronze": (C("b8723a"), C("e0a060")),
    "steel": (C("7d8ba3"), C("c4cfdf")),
    "gold": (C("c99a2a"), C("ffe27a")),
}


def tier(chips):
    return "gold" if chips >= 60 else ("steel" if chips >= 35 else "bronze")


# ---------- primitives (all aliased: these are pixels) ----------

class Layer:
    def __init__(self):
        self.im = Image.new("RGBA", (N, N), (0, 0, 0, 0))
        self.d = ImageDraw.Draw(self.im)

    def rect(self, x0, y0, x1, y1, c):
        self.d.rectangle([x0, y0, x1, y1], fill=c)

    def poly(self, pts, c):
        self.d.polygon([tuple(p) for p in pts], fill=c)

    def circle(self, cx, cy, r, c):
        for y in range(N):
            for x in range(N):
                if (x - cx) ** 2 + (y - cy) ** 2 <= r * r + r * 0.6:
                    self.im.putpixel((x, y), c)

    def ring(self, cx, cy, r0, r1, c):
        for y in range(N):
            for x in range(N):
                d = (x - cx) ** 2 + (y - cy) ** 2
                if r0 * r0 <= d <= r1 * r1 + r1 * 0.6:
                    self.im.putpixel((x, y), c)

    def line(self, x0, y0, x1, y1, c, w=1):
        self.d.line([x0, y0, x1, y1], fill=c, width=w)

    def px(self, x, y, c):
        if 0 <= x < N and 0 <= y < N:
            self.im.putpixel((x, y), c)

    def get(self, x, y):
        if 0 <= x < N and 0 <= y < N:
            return self.im.getpixel((x, y))
        return (0, 0, 0, 0)


def bevel(layer, light=0.30, dark=0.35):
    """Lighten pixels whose top/left neighbour is empty, darken bottom/right ones."""
    src = layer.im.copy()
    for y in range(N):
        for x in range(N):
            p = src.getpixel((x, y))
            if p[3] == 0:
                continue
            up = y == 0 or src.getpixel((x, y - 1))[3] == 0
            lf = x == 0 or src.getpixel((x - 1, y))[3] == 0
            dn = y == N - 1 or src.getpixel((x, y + 1))[3] == 0
            rt = x == N - 1 or src.getpixel((x + 1, y))[3] == 0
            if up or lf:
                layer.im.putpixel((x, y), mix(p, WHITE, light))
            elif dn or rt:
                layer.im.putpixel((x, y), mix(p, INK, dark))


def outline(layer, c=INK):
    src = layer.im.copy()
    for y in range(N):
        for x in range(N):
            if src.getpixel((x, y))[3]:
                continue
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                xx, yy = x + dx, y + dy
                if 0 <= xx < N and 0 <= yy < N and src.getpixel((xx, yy))[3]:
                    layer.im.putpixel((x, y), c)
                    break


def star_pts(cx, cy, r0, r1, n, rot=-math.pi / 2):
    pts = []
    for i in range(n * 2):
        r = r0 if i % 2 == 0 else r1
        a = rot + i * math.pi / n
        pts.append((round(cx + r * math.cos(a)), round(cy + r * math.sin(a))))
    return pts


# ---------- the plate ----------

def chamfer_pts(x0, y0, x1, y1, k):
    return [(x0 + k, y0), (x1 - k, y0), (x1, y0 + k), (x1, y1 - k), (x1 - k, y1), (x0 + k, y1), (x0, y1 - k), (x0, y0 + k)]


def plate(t, glow):
    rim, rim_l = TIERS[t]
    im = Image.new("RGBA", (N, N), BG)
    L = Layer()
    L.im = im
    L.d = ImageDraw.Draw(im)
    L.poly(chamfer_pts(1, 1, 62, 62, 9), INK)
    L.poly(chamfer_pts(2, 2, 61, 61, 8), rim)
    # rim light on the top/left edges, shade bottom/right
    L.line(10, 2, 53, 2, rim_l)
    L.line(2, 10, 2, 53, rim_l)
    L.line(3, 9, 9, 3, rim_l)
    L.line(10, 61, 53, 61, mix(rim, INK, 0.45))
    L.line(61, 10, 61, 53, mix(rim, INK, 0.45))
    L.line(54, 61, 61, 54, mix(rim, INK, 0.45))
    L.poly(chamfer_pts(5, 5, 58, 58, 7), INK)
    face = C("161b24")
    L.poly(chamfer_pts(6, 6, 57, 57, 6), face)
    # a soft glow of the emblem's colour behind it: two dithered rings
    g1 = mix(face, glow, 0.16)
    g2 = mix(face, glow, 0.28)
    for y in range(6, 58):
        for x in range(6, 58):
            if im.getpixel((x, y))[:3] != face[:3]:
                continue
            d = math.hypot(x - 31.5, y - 31.5)
            if d < 17:
                im.putpixel((x, y), g2)
            elif d < 22:
                im.putpixel((x, y), g1 if (x + y) % 2 == 0 or d < 20 else face)
            elif d < 25 and (x + y) % 2 == 0:
                im.putpixel((x, y), g1)
    # panel seams + rivets
    seam = mix(face, INK, 0.5)
    for x in range(12, 52):
        if im.getpixel((x, 9))[:3] == face[:3]:
            im.putpixel((x, 9), seam)
        if im.getpixel((x, 54))[:3] == face[:3]:
            im.putpixel((x, 54), seam)
    for (x, y) in ((9, 9), (54, 9), (9, 54), (54, 54)):
        L.px(x, y, mix(rim, INK, 0.3))
        L.px(x - 1, y - 1, rim_l)
    return im


# ---------- emblems (drawn inside about 12..51) ----------

def e_first_win(L):
    # reticle, a blood drop in the crosshairs
    L.ring(31.5, 31.5, 13, 15, STEEL)
    for a, b in (((31, 10), (32, 19)), ((31, 44), (32, 53)), ((10, 31), (19, 32)), ((44, 31), (53, 32))):
        L.rect(*a, *b, STEEL)
    L.circle(31.5, 35, 6, RED)
    L.poly([(31, 23), (32, 23), (37, 33), (26, 33)], RED)
    L.rect(29, 32, 30, 34, RED_L)
    L.px(29, 31, RED_L)


def e_elite(L):
    # an elite's star in reticle brackets
    L.poly(star_pts(31.5, 32.5, 14, 6, 5), GOLD)
    for sx, sy in ((1, 1), (-1, 1), (1, -1), (-1, -1)):
        x = 31.5 + sx * 19
        y = 31.5 + sy * 19
        x0, x1 = sorted((round(x), round(x - sx * 8)))
        L.rect(x0, round(y) - (1 if sy > 0 else 0), x1, round(y) + (0 if sy > 0 else 1), ORANGE)
        y0, y1 = sorted((round(y), round(y - sy * 8)))
        L.rect(round(x) - (1 if sx > 0 else 0), y0, round(x) + (0 if sx > 0 else 1), y1, ORANGE)


def e_boss(L):
    # a crown, cut through
    L.poly([(15, 41), (15, 22), (22, 31), (31, 17), (32, 17), (41, 31), (48, 22), (48, 41)], GOLD)
    L.rect(15, 41, 48, 46, GOLD_D)
    for x, c in ((22, RED), (31, TEAL), (41, RED)):
        L.rect(x, 42, x + 1, 44, c)
    L.circle(15, 21, 1.5, GOLD)
    L.circle(31.5, 16, 1.5, GOLD)
    L.circle(48, 21, 1.5, GOLD)


def e_boss_after(L):
    # the cut: a dark slash with a bright edge, drawn after the bevel
    for i in range(-1, 1):
        L.line(13, 46 + i, 50, 17 + i, INK)
    L.line(13, 44, 49, 16, WHITE)


def e_clear(L):
    # a flag planted on a hill
    L.poly([(10, 52), (16, 44), (26, 41), (38, 42), (48, 46), (54, 52)], C("4b5a45"))
    L.rect(20, 12, 21, 45, STEEL)
    L.poly([(22, 13), (36, 11), (46, 15), (45, 27), (35, 24), (22, 27)], TEAL)
    L.poly(star_pts(32.5, 19, 4, 2, 5), WHITE)
    L.circle(20.5, 11, 1.5, GOLD)


def e_daily(L):
    # a calendar page, checked
    L.rect(15, 16, 48, 49, C("d9dee6"))
    L.rect(15, 16, 48, 24, RED)
    for x in (21, 31, 41):
        L.rect(x, 12, x + 2, 18, STEEL_D)
    for y in (29, 35, 41):
        for x in (19, 26, 33, 40):
            L.rect(x, y, x + 3, y + 2, C("aeb6c4"))


def e_daily_after(L):
    for i in range(3):
        L.line(20, 36 + i, 27, 43 + i, C("2f9f56"))
        L.line(27, 43 + i, 45, 25 + i, C("2f9f56"))


def e_untouched(L):
    # a clean shield
    L.poly([(16, 14), (47, 14), (47, 32), (43, 42), (32, 51), (31, 51), (20, 42), (16, 32)], BLUE)
    L.poly([(20, 18), (31, 18), (31, 46), (23, 40), (20, 32)], C("8fb2d8"))
    L.poly(star_pts(31.5, 30, 6, 2, 4, 0), WHITE)


def e_untouched_after(L):
    for (x, y) in ((48, 11), (13, 44), (51, 37)):
        L.px(x, y, WHITE)
        L.px(x - 1, y, ICE)
        L.px(x + 1, y, ICE)
        L.px(x, y - 1, ICE)
        L.px(x, y + 1, ICE)


def e_close_call(L):
    # warning sign over an all-but-empty HP bar
    L.poly([(31, 11), (32, 11), (44, 31), (19, 31)], C("d0a12b"))
    L.rect(13, 37, 50, 47, C("2a303b"))


def e_close_call_after(L):
    L.rect(31, 17, 32, 25, INK)
    L.rect(31, 27, 32, 28, INK)
    L.rect(15, 39, 48, 45, C("1a1f28"))
    L.rect(15, 39, 18, 45, RED)
    L.rect(15, 39, 18, 40, RED_L)
    for x in range(22, 48, 5):
        L.rect(x, 39, x, 45, C("2a303b"))


def e_blitz(L):
    # a bolt, with speed lines
    L.poly([(36, 10), (20, 34), (30, 34), (25, 54), (44, 26), (33, 26), (40, 10)], GOLD)
    for y, x0 in ((18, 12), (28, 9), (40, 13)):
        L.rect(x0, y, x0 + 6, y, C("e8ebf0"))


def e_big_hit(L):
    # an impact burst
    L.poly(star_pts(31.5, 31.5, 21, 10, 9, -math.pi / 2 + 0.2), ORANGE)
    L.poly(star_pts(31.5, 31.5, 13, 7, 9, -math.pi / 2 + 0.55), GOLD)
    L.circle(31.5, 31.5, 4, WHITE)


def missile(L, x, y, h):
    # x = left edge (6 wide), y = nose tip, h = body length
    L.poly([(x + 2, y), (x + 3, y), (x + 5, y + 4), (x, y + 4)], RED)
    L.rect(x, y + 5, x + 5, y + h, C("c4cbd6"))
    L.rect(x, y + 9, x + 5, y + 10, STEEL_D)
    L.poly([(x - 2, y + h + 1), (x, y + h - 4), (x, y + h + 1)], STEEL_D)
    L.poly([(x + 7, y + h + 1), (x + 5, y + h - 4), (x + 5, y + h + 1)], STEEL_D)


def e_big_turn(L):
    # a three-missile volley
    for x, y in ((14, 16), (29, 10), (44, 16)):
        L.poly([(x + 1, y + 27), (x + 4, y + 27), (x + 4, y + 33), (x + 2, y + 37), (x + 1, y + 33)], ORANGE)
        missile(L, x - 1, y, 25)


def e_big_turn_after(L):
    for x, y in ((14, 16), (29, 10), (44, 16)):
        L.rect(x + 2, y + 28, x + 3, y + 31, GOLD)


def e_cool_head(L):
    # thermometer at the bottom of its scale, and frost
    L.rect(18, 12, 25, 40, C("d9dee6"))
    L.circle(21.5, 44, 6, C("d9dee6"))
    for y in (17, 22, 27, 32):
        L.rect(26, y, 28, y, STEEL)
    # snowflake
    cx, cy = 40, 26
    for dx, dy in ((1, 0), (0, 1), (1, 1), (1, -1)):
        L.line(cx - 9 * dx, cy - 9 * dy, cx + 9 * dx, cy + 9 * dy, ICE, 2)
    for sx, sy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
        tx, ty = cx + 7 * sx, cy + 7 * sy
        L.line(tx, ty, tx - 3 * sx + 3 * sy, ty - 3 * sy + 3 * sx, ICE)
        L.line(tx, ty, tx - 3 * sx - 3 * sy, ty - 3 * sy - 3 * sx, ICE)


def e_cool_head_after(L):
    L.rect(20, 33, 23, 41, C("3f9fe0"))
    L.circle(21.5, 44, 4, C("3f9fe0"))
    L.rect(20, 42, 20, 43, ICE)


def e_parts_100(L):
    # a gear, with a wrench across it
    pts = []
    teeth = 8
    for i in range(teeth * 4):
        a = i * 2 * math.pi / (teeth * 4) + 0.2
        r = 17 if (i % 4) in (1, 2) else 13
        pts.append((round(31.5 + r * math.cos(a)), round(31.5 + r * math.sin(a))))
    L.poly(pts, STEEL)
    L.circle(31.5, 31.5, 6, C("161b24"))


def e_parts_100_after(L):
    w = Layer()
    w.line(17, 46, 44, 19, ORANGE, 4)
    w.circle(46, 17, 5, ORANGE)
    w.poly([(46, 17), (50, 9), (54, 13)], (0, 0, 0, 0))
    w.circle(15.5, 47.5, 3, ORANGE)
    w.d.polygon([(45, 17), (49, 8), (56, 15)], fill=(0, 0, 0, 0))
    bevel(w)
    outline(w)
    L.im.alpha_composite(w.im)


DIGITS = {
    "1": ["010", "110", "010", "010", "010", "010", "111"],
    "0": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
    "K": ["10001", "10010", "10100", "11000", "10100", "10010", "10001"],
}


def text(L, s, x, y, c, sc=2):
    for ch in s:
        rows = DIGITS[ch]
        for j, row in enumerate(rows):
            for i, v in enumerate(row):
                if v == "1":
                    L.rect(x + i * sc, y + j * sc, x + i * sc + sc - 1, y + j * sc + sc - 1, c)
        x += (len(rows[0]) + 1) * sc


def e_damage_10k(L):
    # 10K over a blast
    L.poly(star_pts(31.5, 31.5, 21, 12, 12, -math.pi / 2), ORANGE)
    L.poly(star_pts(31.5, 31.5, 15, 10, 12, -math.pi / 2 + 0.26), C("f08a3a"))


def e_damage_10k_after(L):
    t = Layer()
    text(t, "10K", 10, 22, GOLD_D, 3)
    text(t, "10K", 10, 21, GOLD, 3)
    for y in range(21, 24):
        for x in range(N):
            if t.get(x, y)[:3] == GOLD[:3] and t.get(x, y - 1)[3] == 0:
                t.px(x, y, C("fff0a8"))
    outline(t)
    L.im.alpha_composite(t.im)


def e_runs_10(L):
    # rank chevrons under a star
    for i, y in enumerate((26, 34, 42)):
        L.poly([(14, y), (31, y - 9), (32, y - 9), (49, y), (49, y + 5), (32, y - 4), (31, y - 4), (14, y + 5)], GOLD)
    L.poly(star_pts(31.5, 12.5, 5, 2, 5), WHITE)


def mech_head(L, x, y, c):
    L.rect(x, y + 3, x + 11, y + 13, c)
    L.rect(x + 2, y, x + 9, y + 3, c)
    L.rect(x - 2, y + 5, x - 1, y + 10, mix(c, INK, 0.3))
    L.rect(x + 12, y + 5, x + 13, y + 10, mix(c, INK, 0.3))
    L.rect(x + 3, y + 15, x + 8, y + 17, STEEL_D)


def e_all_mechs(L):
    # three mech heads side by side, the middle one up front
    mech_head(L, 10, 22, C("c9503a"))
    mech_head(L, 42, 22, C("d0a12b"))
    mech_head(L, 26, 26, BLUE)


def e_all_mechs_after(L):
    for x, y in ((10, 22), (42, 22), (26, 26)):
        L.rect(x + 2, y + 6, x + 9, y + 8, INK)
        L.rect(x + 3, y + 7, x + 8, y + 7, TEAL)
    L.rect(12, 48, 51, 49, STEEL_D)


def e_streak_3(L):
    # three ticked days in a row
    for x in (11, 26, 41):
        L.rect(x, 24, x + 11, 35, C("2a303b"))
    L.rect(22, 29, 25, 30, STEEL_D)
    L.rect(37, 29, 40, 30, STEEL_D)
    L.poly(star_pts(31.5, 46, 4, 2, 5), GOLD)


def e_streak_3_after(L):
    for x in (11, 26, 41):
        for i in range(2):
            L.line(x + 2, 29 + i, x + 4, 31 + i, GREEN)
            L.line(x + 4, 31 + i, x + 9, 26 + i, GREEN)


def e_all_bosses(L):
    # a clipboard of names, all crossed off
    L.rect(15, 13, 48, 52, C("8a5a34"))
    L.rect(18, 17, 45, 50, C("d9dee6"))
    L.rect(25, 11, 38, 17, STEEL)


def e_all_bosses_after(L):
    L.rect(29, 13, 34, 14, INK)
    for y in (23, 31, 39):
        L.rect(21, y, 24, y + 3, C("aeb6c4"))
        L.rect(27, y + 1, 42, y + 2, C("aeb6c4"))
        L.line(20, y + 5, 43, y - 2, RED, 2)
    L.rect(21, 46, 30, 47, C("aeb6c4"))


GLOW = {
    "first_win": RED, "elite": GOLD, "boss": GOLD, "clear": TEAL, "daily": RED,
    "untouched": BLUE, "close_call": RED, "blitz": GOLD, "big_hit": ORANGE,
    "big_turn": ORANGE, "cool_head": ICE, "parts_100": STEEL, "damage_10k": ORANGE,
    "runs_10": GOLD, "all_mechs": TEAL, "streak_3": GREEN, "all_bosses": RED,
}


def icon(a):
    aid = a["id"]
    im = plate(tier(a["chips"]), GLOW[aid])
    L = Layer()
    globals()["e_" + aid](L)
    bevel(L)
    after = globals().get("e_" + aid + "_after")
    if after:
        after(L)
    outline(L)
    im.alpha_composite(L.im)
    return im.convert("RGB")


def locked(im):
    g = im.convert("L")
    return g.point(lambda v: int(14 + v * 0.55)).convert("RGB")


def main():
    with open(os.path.join(ROOT, "data", "achievements.json"), encoding="utf-8") as f:
        defs = json.load(f)["achievements"]
    for sub in ("achieved", "locked"):
        os.makedirs(os.path.join(OUT, sub), exist_ok=True)
    cols = 6
    rows = (len(defs) * 2 + cols - 1) // cols
    sheet = Image.new("RGB", (cols * 136, ((len(defs) + cols - 1) // cols) * 2 * 136), BG[:3])
    for i, a in enumerate(defs):
        small = icon(a)
        for sub, pic in (("achieved", small), ("locked", locked(small))):
            big = pic.resize((N * SCALE, N * SCALE), Image.NEAREST)
            big.save(os.path.join(OUT, sub, a["id"] + ".png"))
            big.save(os.path.join(OUT, sub, a["id"] + ".jpg"), quality=95, subsampling=0)
        r, c = divmod(i, cols)
        sheet.paste(small.resize((128, 128), Image.NEAREST), (c * 136 + 4, r * 2 * 136 + 4))
        sheet.paste(locked(small).resize((128, 128), Image.NEAREST), (c * 136 + 4, r * 2 * 136 + 140))
    sheet.save(os.path.join(HERE, "sheet.png"))
    print("wrote", len(defs), "icons to", OUT)


if __name__ == "__main__":
    main()
