"""Shot lists for the vertical Shorts (TikTok, YouTube Shorts, Reels), 20-35 s each.
Writes one shot list per clip to art_src/shorts/<week>/, to render with art_src/trailer/trailer_edit.py
at 1080x1920 (render_shorts.sh does both). Run from the repo root:
    python art_src/shorts/make_shorts.py week-2026-11-23
The clips and their captions come from the vault note "Frontlines Posting Plan Nov 23 - Dec 6".
Footage is build/trailer/footage/ (art_src/trailer/record.sh); the *_p2 fights are 0.3.0 recordings
with the bosses' phase 2."""
import json, os, sys

END = 1.6  # the end card


def end_card():
    return {"name": "end card", "dur": END, "trans": {"type": "flash", "dur": 0.2},
            "src": "image:art_src/steam_capsules/library_hero_3840x1240.png", "cam": [{"t": 0, "zoom": 1.0, "x": 0.5}],
            "overlays": [{"image": "art_src/steam_capsules/library_logo_1280x720.png", "at": 0.0, "dur": END, "width": 0.94,
                          "y": 0.42, "slam": True, "fade_out": 0},
                         {"text": "Coming to Steam", "at": 0.4, "dur": END - 0.4, "y": 0.6, "size": 110, "style": "panel"}]}


def cap(text, at=0.3, dur=None):
    """A caption under the hook, in the game's glass-panel style."""
    c = {"text": text, "at": at, "y": 0.29, "size": 100, "style": "panel"}
    if dur:
        c["dur"] = dur
    return c


def shot(src, inp, dur, cam=None, speed=None, caps=(), shake=True, trans=None, **kw):
    s = {"name": f"{src}@{inp}", "src": src, "in": inp, "dur": dur}
    if cam:
        s["cam"] = cam
    if speed is not None:
        s["speed"] = speed
    if shake:
        s["shake"] = {"events": ["impact"], "px": 16}
        s["punch"] = {"events": ["boom"], "amp": 0.05}
    if trans:
        s["trans"] = {"type": trans, "dur": 0.3}
    if caps:  # a caption without its own "dur" stays up to the end of its shot
        s["overlays"] = [dict(c, dur=c.get("dur", dur - c["at"])) for c in caps]
    s.update(kw)
    return s


def cam(x, y, z=1.0, *more):
    keys = [{"t": 0, "zoom": z, "x": x, "y": y}]
    for t, x2, y2, z2 in more:
        keys.append({"t": t, "zoom": z2, "x": x2, "y": y2})
    return keys


def part_off(src, x, y, n=1, before=3.0, dur=7.0, caps=()):
    """A part shot off: real time up to the hit, slow motion through it, then real time again."""
    return shot(src, {"event": "destroyed", "n": n, "before": before}, dur,
                speed=[[0, 1.0], [before - 0.1, 0.3], [before + 1.4, 1.0]],
                cam=cam(0.44, 0.5, 1.0, (before - 0.1, x, y, 1.5), (before + 1.4, x, y, 1.5), (dur, 0.44, 0.5, 1.1)),
                caps=caps)


def write(week, name, shots, hook, music_in, music="frontlines_war_select.wav"):
    body = sum(s["dur"] for s in shots)
    shots = shots + [end_card()]
    at = 0.0
    for s in shots:
        s["at"] = round(at, 3)
        at += s["dur"]
    shots[0]["text"] = {"text": hook, "at": 0.0, "dur": body, "y": 0.14, "style": "outline", "size": 195, "band": 0.55}
    spec = {"_note": f"Short '{name}' (vault: Frontlines Posting Plan Nov 23 - Dec 6). {body + END:.1f} s.",
            "fps": 60, "size": [1080, 1920], "audio": f"art_src/trailer_music/{music}",
            "audio_in": music_in, "audio_fade_out": 0.8, "footage": "build/trailer/footage",
            "font": "assets/fonts/VT323-Scaled.ttf", "out": f"build/clips/{week}/{name}.mp4", "shots": shots}
    os.makedirs(f"art_src/shorts/{week}", exist_ok=True)
    with open(f"art_src/shorts/{week}/{name}.json", "w") as f:
        json.dump(spec, f, indent=1)
    print(f"{body + END:5.1f} s  {name}")


def week_2026_11_23(w):
    write(w, "2026-11-23 1200 aim", [
        shot("mining", 6.6, 6.5, cam(0.42, 0.5, 1.2), caps=[cap("Every shot picks a part", 0.4, 4.0)]),
        part_off("mining", 0.37, 0.45, caps=[cap("Its gun: the Thermal Lance", 0.3, 2.6)]),
        shot("mining", 79.4, 5.5, cam(0.44, 0.55, 1.0), speed=1.6, caps=[cap("One less attack, every turn", 0.3)]),
    ], "Shoot the gun off\nthe enemy mech", 22.0)
    write(w, "2026-11-23 1800 refit", [
        shot("hangar_swap", 1.2, 4.0, cam(0.2, 0.3, 1.0), shake=False, cursor=True,
             caps=[cap("Each mech has a grid", 0.3)]),
        shot("refit", 0.5, 9.2, shake=False, cursor=True, trans="dip",
             follow={"events": ["mouse", "pick", "drop"], "zoom": 1.0, "lag": 0.15},
             caps=[cap("Grinder Maw: 4 cells", 0.3, 4.0), cap("= Chew, Maul, Devour", 4.6, 4.4)]),
        shot("heat", 7.4, 6.0, cam(0.42, 0.62, 1.1), trans="flash", caps=[cap("...and here they are", 0.3)]),
    ], "Your mech's\ninventory is\nyour deck", 10.0)
    write(w, "2026-11-24 1200 heat", [
        shot("heat", 6.2, 6.6, cam(0.354, 0.657, 1.6, (6.6, 0.37, 0.64, 1.9)), shake=False,
             punch={"events": ["card"], "amp": 0.04}, caps=[cap("Every card costs Heat", 0.3, 3.0), cap("14 is the limit", 3.6)]),
        shot("heat", 12.1, 4.2, cam(0.4, 0.55, 1.2, (2.5, 0.42, 0.6, 1.0)), speed=[[0, 0.35]], trans="flash",
             caps=[cap("OVERHEAT", 0.6)]),
        shot("heat", 13.9, 7.0, cam(0.47, 0.7, 1.0), speed=1.6, caps=[cap("Your mech burns itself", 0.3)]),
        shot("heat", 24.6, 3.0, cam(0.42, 0.6, 1.0), caps=[cap("Worth it?", 0.3)]),
    ], "One more card\nwon't overheat\nme, right?", 26.0)
    write(w, "2026-11-25 1200 anchor", [
        shot("anchor_p2", 0.2, 4.0, cam(0.5, 0.35, 1.3, (4.0, 0.5, 0.45, 1.0)), speed=1.1,
             caps=[cap("Anchor, the Shipyard's boss", 0.3)]),
        shot("anchor_p2", 34.9, 4.6, cam(0.5, 0.45, 1.1), trans="flash", caps=[cap("Break it to half HP...", 0.3)]),
        shot("anchor_p2", 57.8, 7.5, speed=[[0, 1.0], [1.4, 0.7], [5.2, 1.0]],
             cam=cam(0.48, 0.45, 1.0, (1.2, 0.48, 0.45, 1.0), (4.5, 0.5, 0.33, 1.4), (7.5, 0.5, 0.33, 1.5)),
             caps=[cap("...and it changes", 4.0)]),
        shot("anchor_p2", 63.4, 9.0, cam(0.5, 0.5, 1.0), speed=1.6, trans="dip", caps=[cap("Phase 2 hits harder", 0.3)]),
    ], "The first boss\nhas a phase 2", 30.0)
    write(w, "2026-11-25 1800 jackal", [
        shot("jackal", 7.3, 6.2, cam(0.42, 0.5, 1.1), caps=[cap("Arc Sentry: one gun", 0.3)]),
        part_off("archives", 0.367, 0.41, caps=[cap("The Arc Whip", 0.3, 2.6)]),
        shot("archives", 54.0, 7.0, cam(0.47, 0.62, 1.0), speed=2.0, caps=[cap("Now it can barely fight", 0.3)]),
    ], "It only had one gun.\nNot anymore.", 30.0)
    write(w, "2026-11-26 1200 hangar", [
        shot("hangar_swap", 1.2, 7.0, cam(0.5, 0.5, 1.0), shake=False, cursor=True, caps=[cap("Three mechs", 0.3)]),
        shot("redline", 7.9, 4.2, cam(0.45, 0.6, 1.0), trans="flash", caps=[cap("Redline: light", 0.2)]),
        shot("jackal", 7.9, 4.2, cam(0.42, 0.55, 1.0), trans="flash", caps=[cap("Jackal: medium", 0.2)]),
        shot("anchor", 5.7, 4.0, cam(0.47, 0.6, 1.0), trans="flash", caps=[cap("Bastion: heavy", 0.2)]),
    ], "Light, medium\nor heavy?", 4.0)
    write(w, "2026-11-26 1800 map", [
        shot("map", 0.3, 6.0, cam(0.5, 0.78, 1.25, (5.5, 0.5, 0.25, 1.25)), shake=False,
             caps=[cap("Pick a path", 0.5)]),
        shot("event", 1.0, 3.8, cam(0.40, 0.5, 1.0), shake=False, trans="pixelize", caps=[cap("Events", 0.2)]),
        shot("shop", 1.0, 3.8, cam(0.19, 0.5, 1.0), shake=False, trans="pixelize", caps=[cap("Shops", 0.2)]),
        shot("triple", 36.3, 4.0, cam(0.35, 0.5, 1.0), trans="pixelize", caps=[cap("Elites", 0.2)]),
        shot("anchor_p2", 60.5, 4.0, cam(0.5, 0.35, 1.2), trans="flash", caps=[cap("The boss", 0.2)]),
    ], "Pick your route\nto the boss", 20.0)
    write(w, "2026-11-27 1200 hangar_swap", [
        shot("refit", 0.5, 9.2, shake=False, cursor=True,
             follow={"events": ["mouse", "pick", "drop"], "zoom": 1.35, "lag": 0.15},
             caps=[cap("Swap in a part", 0.3, 4.5), cap("New part, new cards", 5.0)]),
        shot("anchor", 5.0, 5.6, cam(0.47, 0.6, 1.1), trans="flash", caps=[cap("Chew, then Maul", 0.3)]),
        shot("shipyard_pair", 9.0, 5.0, cam(0.4, 0.55, 1.1), caps=[cap("Spike 'Em", 0.3)]),
    ], "Swap one part,\nchange the\nwhole deck", 10.0)
    write(w, "2026-11-27 1800 mining", [
        shot("mining", 6.4, 5.0, cam(0.42, 0.5, 1.3, (5.0, 0.44, 0.55, 1.15)), caps=[cap("Ember Hound", 0.3)]),
        part_off("mining", 0.37, 0.45, before=2.4, dur=5.5, caps=[cap("Lance: gone", 2.6)]),
        part_off("archives", 0.367, 0.41, before=2.4, dur=5.5, caps=[cap("Arc Whip: gone", 2.6)]),
        part_off("shipyard_pair", 0.3826, 0.4577, before=2.4, dur=5.5, caps=[cap("Redirect Spike: gone", 2.6)]),
    ], "Every enemy is\nbuilt from parts\nyou can break", 30.0)


def rehook(src_week, src_name, week, name, hook):
    """The same clip with a new hook (the plan's "-re" posts: did the clip or the hook make the difference?)."""
    spec = json.load(open(f"art_src/shorts/{src_week}/{src_name}.json"))
    spec["shots"][0]["text"]["text"] = hook
    spec["out"] = f"build/clips/{week}/{name}.mp4"
    spec["_note"] = f"Short '{name}': '{src_name}' with a new hook."
    os.makedirs(f"art_src/shorts/{week}", exist_ok=True)
    with open(f"art_src/shorts/{week}/{name}.json", "w") as f:
        json.dump(spec, f, indent=1)
    print(f"   re   {name}")


def week_2026_11_30(w):
    w1 = "week-2026-11-23"
    rehook(w1, "2026-11-23 1200 aim", w, "2026-11-30 1800 aim-re", "This mech is about\nto lose its gun")
    rehook(w1, "2026-11-23 1800 refit", w, "2026-12-02 1800 refit-re", "Inventory Tetris,\nbut it's your deck")
    rehook(w1, "2026-11-24 1200 heat", w, "2026-12-05 1200 heat-re", "Never play\nthe last card")
    write(w, "2026-12-01 1200 heat-edge", [
        shot("anchor", 4.0, 7.6, cam(0.355, 0.655, 1.6, (7.6, 0.37, 0.64, 1.9)), shake=False,
             punch={"events": ["card"], "amp": 0.04}, caps=[cap("Heat climbs with every card", 0.3, 4.0)]),
        shot("anchor", 11.5, 1.8, cam(0.37, 0.64, 1.9), speed=0, shake=False, caps=[cap("Do I play it?", 0.1)]),
        shot("heat", 12.1, 4.2, cam(0.4, 0.55, 1.2, (2.5, 0.42, 0.6, 1.0)), speed=[[0, 0.35]], trans="flash",
             caps=[cap("I played it", 0.6)]),
        shot("heat", 13.9, 6.0, cam(0.47, 0.7, 1.0), speed=1.6, caps=[cap("Overheat: 29 damage to me", 0.3)]),
    ], "13 out of 14 Heat.\nDo I play it?", 26.0)
    write(w, "2026-12-03 1800 redline", [
        shot("shipyard_pair", 7.3, 5.0, cam(0.38, 0.5, 1.2), caps=[cap("Redirect Spike soaks the hits", 0.3)]),
        part_off("redline", 0.4247, 0.493, dur=7.0, caps=[cap("Redline breaks it first", 0.3, 2.6)]),
        shot("shipyard_pair", 26.2, 3.2, cam(0.38, 0.5, 1.2), trans="flash", caps=[cap("Now the gun is open", 0.2)]),
        shot("shipyard_pair", 60.4, 3.2, cam(0.38, 0.5, 1.2), caps=[cap("Scatter Shot: 20", 0.2)]),
    ], "Break the\nshield first", 22.0)
    # cipher_t4 / bedrock_t4: the first turns of each fight; *_tf: the fight opening at threat 4, on the
    # boss's intro line and its whole phase-2 transformation (record.sh --mode=screen ... --threat=4)
    for name, boss, where, hook, music_in in [("2026-11-30 1200 cipher", "cipher", "The Data Archives' boss", "Boss two:\nCipher", 30.0),
                                             ("2026-12-03 1200 bedrock", "bedrock", "The Mining Grounds' boss", "Boss three:\nBedrock", 34.0)]:
        write(w, name, [
            shot(f"{boss}_t4", 5.0, 6.6, cam(0.5, 0.42, 1.1), caps=[cap(where, 0.3)]),
            shot(f"{boss}_tf", 4.2, 12.0, cam(0.5, 0.4, 1.0, (4.0, 0.5, 0.4, 1.0), (9.0, 0.5, 0.36, 1.35)),
                 speed=[[0, 1.0], [4.0, 0.8]], trans="flash", caps=[cap("At half HP...", 0.3, 4.0), cap("...it changes", 4.8)]),
            shot(f"{boss}_tf", 16.0, 5.5, cam(0.5, 0.36, 1.35, (5.5, 0.5, 0.45, 1.0)), caps=[cap("Phase 2", 0.3)]),
        ], hook, music_in)
    write(w, "2026-12-04 1200 anchor-win", [
        shot("anchor", 49.3, 4.5, cam(0.48, 0.6, 1.0), caps=[cap("Anchor hits hard", 0.3)]),
        shot("anchor", 51.0, 5.0, cam(0.47, 0.45, 1.15), trans="flash", caps=[cap("Go for the hammer", 0.3)]),
        shot("anchor", 58.4, 4.5, cam(0.48, 0.6, 1.0), speed=1.5, caps=[cap("Hold on...", 0.3)]),
        shot("anchor", {"event": "game_over", "before": 1.5}, 5.0, speed=[[0, 1.0], [1.3, 0.35]],
             cam=cam(0.5, 0.45, 1.0, (1.3, 0.54, 0.45, 1.5)), trans="flash", caps=[cap("It overheats itself", 0.3)]),
        shot("anchor", {"event": "game_over", "before": -1.0}, 3.0, cam(0.5, 0.5, 1.0), caps=[cap("Shipyard cleared", 0.3)]),
    ], "How the first\nboss goes down", 30.0)
    write(w, "2026-12-04 1800 archives", [
        shot("archives", 5.0, 4.5, cam(0.5, 0.45, 1.0, (4.5, 0.45, 0.45, 1.2)), shake=False,
             caps=[cap("The Data Archives", 0.3)]),
        part_off("archives", 0.367, 0.41, n=1, dur=6.5, caps=[cap("Arc Sentries", 0.3, 2.6)]),
        part_off("archives", 0.6041, 0.4481, n=2, dur=6.5, caps=[cap("One Arc Whip at a time", 0.3, 2.6)]),
        shot("archives", {"event": "game_over", "before": 1.0}, 4.0, cam(0.5, 0.5, 1.0), trans="flash",
             caps=[cap("Front cleared", 1.0)]),
    ], "Fighting through\nthe Data Archives", 24.0)


WEEKS = {"week-2026-11-23": week_2026_11_23, "week-2026-11-30": week_2026_11_30}

if __name__ == "__main__":
    for w in sys.argv[1:] or WEEKS:
        WEEKS[w](w)
