"""Rebuilds shotlist.json for custom_trailer_music.mp3 (5 s cut off its start, 72.3 s): ~95 bpm, a beat
0.6315 s, a bar 2.526 s, the first beat 0.06 s in. Keeps each shot's look from the 120 bpm cut and moves
the cuts onto this music's beats and sections (the drop at 30.4, the slams at 38.0/40.5/43.0, the quiet
43-51, the build to the big hit at 64.6, the outro from 65.7). Run once; shotlist.json is the result."""
import json, copy
SRC, P = "art_src/trailer/shotlist_120bpm.json", "art_src/trailer/shotlist.json"
old = {s["name"]: s for s in json.load(open(SRC))["shots"]}
spec = json.load(open(SRC))
BEAT = 0.6315
def b(k): return round(0.06 + BEAT * k, 3) if k else 0.0
shots = []
def put(name, k0, k1, scale=False, **chg):
    s = copy.deepcopy(old[name]) if name in old else {"name": name}
    at, end = b(k0), b(k1)
    if scale and "dur" in s:  # stretch the shot's own keys with it
        r = (end - at) / s["dur"]
        for c in s.get("cam", []): c["t"] = round(c["t"] * r, 3)
        if isinstance(s.get("shake"), list): s["shake"] = [[round(t * r, 3), px] for t, px in s["shake"]]
        if isinstance(s.get("punch"), list): s["punch"] = [round(t * r, 3) for t in s["punch"]]
        if isinstance(s.get("speed"), list): s["speed"] = [[round(t * r, 3), v] for t, v in s["speed"]]
    s["at"], s["dur"] = at, round(end - at, 3)
    if "text" in s and "dur" in old.get(name, {}) and s["text"]["dur"] >= old[name]["dur"]:
        s["text"]["dur"] = s["dur"]
    s.update(chg)
    shots.append(s)

# 1 cold open, then the mech and its parts (beats 0-28)
put("1a beam blows a part off anchor", 0, 4, scale=True)
put("1b push toward anchor", 4, 8, scale=True, punch=[2.3], shake=[[2.3, 14]])
put("1c choose your mech", 8, 16)
put("2 customize your parts", 16, 28)
# 3-4 the fight (28-48): the slow open, then four hits of three beats each
put("3 your turn", 28, 36, scale=True)
for i, n in enumerate(["4a spike 'em on the warden", "4b redline takes a hit", "4c jackal whiplash", "4d victory"]):
    put(n, 36 + 3 * i, 39 + 3 * i)
# 5 the drop (48-60): the heavy section, then four half-beat flashes into the heat
put("5a mining grounds", 48, 52, scale=True, **{"in": {"event": "impact", "n": 2, "before": round(BEAT * 2, 3)}})
put("5b redline attacks", 52, 55, scale=True)
put("5c jackal takes a hit", 55, 56, scale=True)
put("5d close hit 2", 56, 57)
put("5e three enemies", 57, 58)
for i in range(4):
    put(f"5f flash {i + 1}", 58 + i * 0.5, 58.5 + i * 0.5)
# 6 the heat (60-75): it climbs over the slams, and overheats on the last one (43.0)
put("6a heat climbs", 60, 66.45, scale=True)
put("6b overheat", 66.45, 70)
# the Operator over the quiet (70-76)
put("6c the operator", 70, 76)
# 7 push the front (76-88): walls 4, table 3, map 2, then a beat each
put("7a war room walls", 76, 80)
shots[-1]["text"]["dur"] = round(b(85) - b(76), 3)
put("7b war table", 80, 83)
put("7c sector map", 83, 85, scale=True)
put("7d event", 85, 86)
put("7e shop", 86, 87)
put("7f hangar", 87, 88, punch=[0.0, 0.316])
# 8 the bosses (88-97): three beats each on their Collimator's line, a slow push for tension
TENSE = lambda: [{"t": 0, "zoom": 1.2, "x": 0.5, "y": 0.3}, {"t": 1.894, "zoom": 1.45, "x": 0.5, "y": 0.3, "ease": "linear"}]
for i, (boss, label) in enumerate([("anchor", "8a anchor"), ("cipher", "8b cipher"), ("bedrock", "8c bedrock")]):
    s = {"name": f"{label}, their line", "src": f"{boss}_tf", "in": 5.6, "cam": TENSE(),
         "shake": [[0.0, 8]], "trans": {"type": "flash", "dur": 0.15} if i == 0 else {"type": "dip", "dur": 0.3}}
    if i == 0:
        s["text"] = {"text": "CONFRONT DEAD ALLIES", "at": 0.0, "dur": round(b(97) - b(88), 3), "pos": "bottom", "size": 130}
    old[s["name"]] = s
    put(s["name"], 88 + 3 * i, 91 + 3 * i)
# their phase 2 (97-100): a beat each, flashing in
# (Anchor's from its phase-2 fight: in anchor_tf the pointer rests on it, so its parts grid covers the sprite)
for i, (boss, src, t_in, y) in enumerate([("anchor", "anchor_p2", 61.7, 0.3), ("cipher", "cipher_tf", 12.4, 0.36),
                                          ("bedrock", "bedrock_tf", 12.8, 0.36)]):
    s = {"name": f"8p {boss} phase 2", "src": src, "in": t_in, "trans": {"type": "flash", "dur": 0.15},
         "cam": [{"t": 0, "zoom": 1.55, "x": 0.5, "y": y}, {"t": 0.63, "zoom": 1.4, "x": 0.5, "y": y + 0.02, "ease": "out"}],
         "shake": [[0.0, 18]], "punch": [0.0], "sfx_cues": [[0.0, "hit_heavy", 0.8]] + ([[0.0, "boss_phase", 0.9]] if i == 0 else [])}
    old[s["name"]] = s
    put(s["name"], 97 + i, 98 + i)
# the killing blow (100-102), the stabs on the big hit (102-104), the title over the outro
put("8e the killing blow", 100, 102)
for i, n in enumerate(["9a stab 1", "9a stab 2", "9a stab 3", "9a victory"]):
    put(n, 102 + i * 0.5, 102.5 + i * 0.5, sfx_pre=0.15)
put("9b title", 104, 104)
t = shots[-1]; t["dur"] = round(72.32 - t["at"], 3)
for o in t["overlays"]:
    o["dur"] = round(t["dur"] - o["at"], 3)
    if o.get("image") == "art_src/steam_capsules/library_logo.png":  # moved 2026-11-18, the same file
        o["image"] = "art_src/steam_capsules/old/library_logo_1262x346.png"
spec["shots"] = shots
spec["audio"] = "art_src/trailer_music/custom_trailer_music.mp3"
spec["audio_in"] = 5.0
spec["audio_fade_out"] = 1.2
# the music file peaks at -7 dB: +6 dB brings it near full scale; the game's sounds sit a few dB under it
spec["sfx"] = {"dir": "build/trailer/sfx", "gain": 0.3, "music_gain": 2.0,
               "keys": ["fire_*", "hit*", "destroyed", "shield", "miss", "overheat", "boss_phase"]}
spec["_note"] = ("The trailer, from the vault note 'Frontlines Trailer Edit Plan'. Timed to custom_trailer_music.mp3 "
                 "from 5 s in (about 95 bpm: a beat 0.6315 s, a bar 2.526 s, the first beat at 0.06 s); built by "
                 "retime_custom.py from the 120 bpm cut. Game sounds: sfx_dump.gd + sfx_align.py (see README).")
json.dump(spec, open(P, "w"), indent=1)
print(len(shots), "shots, ends", shots[-1]["at"] + shots[-1]["dur"])
