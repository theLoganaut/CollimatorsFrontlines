"""Lines up an events-only replay's sounds with recorded footage and writes the footage's
<name>.sfx.json (just the sfx events, on the footage's frames).
    python art_src/trailer/sfx_align.py <footage name> <replay events.json>

A replay of an old recording can drift from it (the rules or enemies changed since), so the two
event logs are matched event by event (an in-order match of cards, impacts and DESTROYED booms with
the same target and damage), and each sound moves with the matched event nearest it. A sound with
no matched event within MAX_GAP seconds is left out: what it belonged to isn't in the footage.
Where the replay drifted away, the footage's own events fill in: a card's firing sound and its hit,
learned from every replay that played that card (sfx_*.events.json), DESTROYED's boom and the
overheat alarm."""
import glob
import json, sys, os
F = "build/trailer/footage"
KINDS = ("impact", "boom", "card", "turn")
MAX_GAP = 1.5

def token(e):
    return (e["type"], e.get("who", e.get("by", "")), e.get("damage", e.get("card", e.get("turn", ""))))

def match(a, b):
    """Longest in-order match of two event lists by token: [(i in a, j in b)]."""
    n, m = len(a), len(b)
    L = [[0] * (m + 1) for _ in range(n + 1)]
    for i in range(n - 1, -1, -1):
        for j in range(m - 1, -1, -1):
            L[i][j] = L[i + 1][j + 1] + 1 if token(a[i]) == token(b[j]) else max(L[i + 1][j], L[i][j + 1])
    out, i, j = [], 0, 0
    while i < n and j < m:
        if token(a[i]) == token(b[j]):
            out.append((i, j)); i += 1; j += 1
        elif L[i + 1][j] >= L[i][j + 1]:
            i += 1
        else:
            j += 1
    return out

def learn():
    """card name -> (fire key, hit key), from every replay log: the sounds right after the card."""
    out = {}
    for path in glob.glob(os.path.join(F, "sfx_*.events.json")):
        ev = json.load(open(path))["events"]
        for i, e in enumerate(ev):
            if e["type"] != "card" or e["card"] in out:
                continue
            fire = hit = None
            for f in ev[i + 1:]:
                if f["frame"] > e["frame"] + 90 or f["type"] == "card":
                    break
                if f["type"] == "sfx" and f["key"].startswith("fire_") and fire is None:
                    fire = (f["key"], f["frame"] - e["frame"])
                if f["type"] == "sfx" and f["key"].startswith("hit") and f["key"] != "hit_heavy" and hit is None:
                    hit = f["key"]
            if fire or hit:
                out[e["card"]] = (fire, hit)
    return out

def fill(ref, sfx, fps):
    """Sounds for the footage's cards, impacts and booms that have none near them."""
    known = learn()
    have = lambda f, pre: any(abs(e["frame"] - f) <= 6 and e["key"].startswith(pre) for e in sfx)
    add, last = [], {}
    for e in ref["events"]:
        f = e["frame"]
        if e["type"] == "card":
            last[e["by"]] = e["card"]
            fire = known.get(e["card"], (None, None))[0]
            if fire and not have(f + fire[1], "fire_"):
                add.append({"frame": f + fire[1], "key": fire[0]})
        elif e["type"] == "impact" and not have(f, "hit"):
            attacker = "player" if e.get("who") != "player" else next((k for k in last if k != "player"), "")
            hit = known.get(last.get(attacker, ""), (None, None))[1] or "hit_gun"
            add.append({"frame": f, "key": hit})
            if e.get("damage", 0) >= 20:
                add.append({"frame": f, "key": "hit_heavy", "db": -4.0})
        elif e["type"] == "overheat" and e.get("by") == "player" and not have(f, "overheat"):
            add.append({"frame": f, "key": "overheat"})
        elif e["type"] == "boom" and not have(f, "destroyed"):
            add.append({"frame": f, "key": "destroyed", "db": 2.0})
    for a in add:
        a.update({"type": "sfx", "t": round(a["frame"] / fps, 3), "pitch": 1.0, "filled": True})
        a.setdefault("db", 0.0)
    return add

def main():
    name, rep = sys.argv[1], sys.argv[2]
    ref = json.load(open(os.path.join(F, name + ".events.json")))
    new = json.load(open(rep))
    fps = new.get("fps", 60)
    a = [e for e in ref["events"] if e["type"] in KINDS]
    b = [e for e in new["events"] if e["type"] in KINDS]
    # drop pairs whose offset jumps from their neighbours' (a token that matched by chance)
    pairs = [(b[j]["frame"], a[i]["frame"]) for i, j in match(a, b)]
    good = []
    for k, (fb, fa) in enumerate(pairs):
        near = [pa - pb for pb, pa in pairs[max(0, k - 3):k + 4]]
        near.sort()
        if abs((fa - fb) - near[len(near) // 2]) <= 20:
            good.append((fb, fa))
    sfx, dropped = [], 0
    for e in new["events"]:
        if e["type"] != "sfx" or not good:
            continue
        fb, fa = min(good, key=lambda p: abs(p[0] - e["frame"]))
        if abs(fb - e["frame"]) > MAX_GAP * fps:
            dropped += 1
            continue
        f = e["frame"] + fa - fb
        sfx.append(dict(e, frame=f, t=round(f / fps, 3)))
    filled = fill(ref, sfx, fps)
    sfx = sorted(sfx + filled, key=lambda e: e["frame"])
    offs = sorted(fa - fb for fb, fa in good)
    print(f"{name}: {len(good)}/{len(a)} footage events matched (offset {offs[0] if offs else 0:+d}..{offs[-1] if offs else 0:+d} frames); "
          f"{len(sfx) - len(filled)} sounds placed, {dropped} left out, {len(filled)} filled in from the footage")
    json.dump({"matched": len(good), "of": len(a), "events": sfx},
              open(os.path.join(F, name + ".sfx.json"), "w"), indent=1)

if __name__ == "__main__":
    main()
