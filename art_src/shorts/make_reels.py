"""Narration reels: enemy sprites, bosses and the world's lore, for Logan to narrate over.
For each reel this writes art_src/shorts/<folder>/<name>.reel.json (rendered by reel.py), and beside the
video in build/clips/<folder>/: <name>.txt (the caption to paste) and <name>.script.txt (the narration,
timed to the cards). Run from the repo root: python art_src/shorts/make_reels.py
Enemy facts come from the vault note "Frontlines Enemies"; the world from "Frontlines Game Overview"."""
import json, os

FL_TAIL = "Collimators: Frontlines, a mech deckbuilder I'm making solo. #indiedev #gamedev #deckbuilder #mechs #roguelike"
BG = {"shipyard": "assets/backgrounds/shipyard_regular.png", "mining": "assets/backgrounds/mining_grounds_regular.png",
      "archives": "assets/backgrounds/data_archives_regular.png"}
BOSS_BG = {"shipyard": "assets/backgrounds/shipyard_boss_alt.png", "mining": "assets/backgrounds/mining_grounds_boss.png",
           "archives": "assets/backgrounds/data_archives_boss.png"}
ANIM = {"dust_devil": 8}


def enemy(eid, name, line, say, loc, dur=3.8, tag=None, bg=None):
    c = {"dur": dur, "bg": bg or BG[loc], "sprite": (f"assets/mechs/{eid}.png" if eid.endswith("_front") else f"assets/enemies/{eid}.png"), "name": name.upper(), "line": line, "say": say}
    if eid in ANIM:
        c.update(sprite=f"assets/enemies/{eid}_anim.png", frames=ANIM[eid])
    if tag:
        c["tag"] = tag
    return c


def boss_pair(eid, name, line, say, loc, dur=7.0, tag=None):
    return {"dur": dur, "bg": BOSS_BG[loc], "sprite": f"assets/enemies/{eid}.png", "second_at": 2.2,
            "sprite2": f"assets/enemies/{eid}_p2_anim.png", "frames2": 12, "name": name.upper(), "line": line,
            "tag": tag, "say": say}


def picture(path, line, say, dur=5.0):
    return {"dur": dur, "image": path, "line": line, "say": say}


def reel(folder, name, hook, cards, caption, music="frontlines_dark.wav", music_in=0.0, gain=-14):
    os.makedirs(f"art_src/shorts/{folder}", exist_ok=True)
    os.makedirs(f"build/clips/{folder}", exist_ok=True)
    spec = {"out": f"build/clips/{folder}/{name}.mp4", "hook": hook, "music": f"art_src/trailer_music/{music}",
            "music_in": music_in, "music_gain_db": gain, "cards": [{k: v for k, v in c.items() if k != "say"} for c in cards]}
    with open(f"art_src/shorts/{folder}/{name}.reel.json", "w") as f:
        json.dump(spec, f, indent=1)
    total = sum(c["dur"] for c in cards)
    lines = [f"{hook.replace(chr(10), ' ')}  ({total:.0f} s)", "",
             "Narration script. A guide, not lines to read word for word: each line starts when its card appears.",
             "Talk at an easy pace; the music is already turned down to sit under your voice.", ""]
    at = 0.0
    for c in cards:
        label = c.get("name") or c.get("line", "")
        lines.append(f"{int(at // 60)}:{at % 60:04.1f}  [{label}]  {c['say']}")
        at += c["dur"]
    with open(f"build/clips/{folder}/{name}.script.txt", "w", encoding="utf8") as f:
        f.write("\n".join(lines) + "\n")
    with open(f"build/clips/{folder}/{name}.txt", "w", encoding="utf8") as f:
        f.write(caption + "\n\n" + FL_TAIL + "\n")
    print(f"{total:5.1f} s  {folder}/{name}")


def all_reels():
    # ---------- week 2: the three bosses' phase 2 (works without narration, music at full level) ----------
    reel("week-2026-11-30", "2026-12-02 1200 bosses-p2", "Every boss has\na phase 2", [
        enemy("anchor", "Half HP...", "Break a boss to half its HP", "Every boss in Frontlines changes when you break it to half HP.",
              "shipyard", dur=3.0, bg=BOSS_BG["shipyard"]),
        boss_pair("anchor", "Anchor", "Its breach charges go off", "Anchor's chest and gun start to burn, and its breach charges go off.",
                  "shipyard", tag="SHIPYARD"),
        boss_pair("cipher", "Cipher", "Its tails start to whip", "Cipher's tails whip and its shoulders glow.", "archives", tag="DATA ARCHIVES"),
        boss_pair("bedrock", "Bedrock", "It digs in", "Bedrock's drill spins up, and it digs in.", "mining", tag="MINING GROUNDS"),
    ], "All three bosses in Collimators: Frontlines transform at half HP. Which one looks worst to fight?",
        music="frontlines_war_select.wav", music_in=56.0 - 20.0, gain=-3)

    # ---------- the bank: post any week from week 3 on ----------
    reel("bank", "enemies-shipyard", "Meet the Shipyard's\nnew enemies", [
        picture("assets/backgrounds/shipyard_regular.png", "The Shipyard: the first front",
                "This is the Shipyard, the first front. Here's who's waiting there now.", dur=3.6),
        enemy("gaffhook", "Gaffhook", "Harpoons one of your weapons", "Gaffhook harpoons one of your weapons, then stabs it.", "shipyard"),
        enemy("kettle", "Kettle", "Slugs Heat onto you", "Kettle pumps Heat onto you, and the rain won't let you vent it.", "shipyard"),
        enemy("weldwright", "Weldwright", "Jams your best weapon", "Weldwright jams your strongest weapon and patches itself up.", "shipyard"),
        enemy("stevedore", "Stevedore", "Pins a part, then crushes it", "Stevedore pins one part, and crushes it next turn.", "shipyard"),
        enemy("deck_gunner", "Deck Gunner", "Jams what you attack with", "Deck Gunner jams whatever you attack with.", "shipyard"),
        enemy("hull_ripper", "Hull Ripper", "Strips your shields", "Hull Ripper strips your shields right off.", "shipyard"),
        enemy("frogman", "Frogman", "Small, cheap, annoying", "And Frogman: small, cheap, and full of acid.", "shipyard"),
        enemy("anchor", "Anchor", "Waiting at the end", "At the end of it all: Anchor.", "shipyard", dur=3.4, bg=BOSS_BG["shipyard"]),
    ], "Seven new enemies in the Shipyard, the first front of my mech deckbuilder. Which one do you break first?")
    reel("bank", "enemies-mining", "Meet the Mining\nGrounds' new enemies", [
        picture("assets/backgrounds/mining_grounds_regular.png", "The Mining Grounds",
                "The Mining Grounds, the second front. Seven new enemies dig in here.", dur=3.6),
        enemy("crusher", "Crusher", "Chews your weakest part", "Crusher chews your weakest part and heals off the damage.", "mining"),
        enemy("powder_monkey", "Powder Monkey", "Charges that ignore shields", "Powder Monkey lobs charges that go straight through shields.", "mining"),
        enemy("leacher", "Leacher", "Soaks you in acid", "Leacher soaks you in acid, then tears open what's dissolving.", "mining"),
        enemy("shaftsinker", "Shaftsinker", "One enormous blow a turn", "Shaftsinker winds up one enormous blow a turn.", "mining"),
        enemy("dust_devil", "Dust Devil", "Built for the dust", "Dust Devil hits twice as hard while you're blinded by smoke.", "mining"),
        enemy("fuse", "Fuse", "Sets a charge for next turn", "Fuse sets a charge, and it goes off next turn.", "mining"),
        enemy("mole", "Mole", "Finishes off damaged weapons", "And Mole finishes off any weapon you've let get damaged.", "mining"),
        enemy("bedrock", "Bedrock", "Waiting at the bottom", "Waiting at the bottom: Bedrock.", "mining", dur=3.4, bg=BOSS_BG["mining"]),
    ], "Seven new enemies in the Mining Grounds. Every one is built from parts you can shoot off.")
    reel("bank", "enemies-archives", "Meet the Data\nArchives' new enemies", [
        picture("assets/backgrounds/data_archives_regular.png", "The Data Archives",
                "The Data Archives. The enemies here fight with your own tricks.", dur=3.6),
        enemy("firewall", "Firewall", "Hit it, and you get shocked", "Firewall barely attacks. Hit it, and your part comes back Shocked or Jammed.", "archives"),
        enemy("mimic", "Mimic", "Steals your protocol", "Mimic steals the protocol you had ready and uses it on you.", "archives"),
        enemy("coldline", "Coldline", "Freezes one of your weapons", "Coldline freezes one of your weapons solid.", "archives"),
        enemy("cable_rat", "Cable Rat", "Builds Shock, then dumps it", "Cable Rat builds up Shock on one part, then dumps it all at once.", "archives"),
        enemy("watchdog", "Watchdog", "Already locked on", "Watchdog shows up already locked on to you.", "archives"),
        enemy("redactor", "Redactor", "Wipes your protocol", "Redactor wipes the protocol you had waiting.", "archives"),
        enemy("ghostnode", "Ghostnode", "Makes you miss", "And Ghostnode makes your shots hit parts you didn't aim at.", "archives"),
        enemy("cipher", "Cipher", "Waiting in the stacks", "Somewhere in the stacks: Cipher.", "archives", dur=3.4, bg=BOSS_BG["archives"]),
    ], "Seven new enemies in the Data Archives, and most of them fight with your own tricks.")
    reel("bank", "elites", "The new elites", [
        enemy("pile_driver", "Pile Driver", "One huge swing at a time", "Pile Driver: one huge swing at a time, and you can see it coming.",
              "shipyard", dur=4.3, tag="SHIPYARD", bg="assets/backgrounds/shipyard_elite.png"),
        enemy("breakwater", "Breakwater", "Artillery from the smoke", "Breakwater shells you for two turns from inside its own smoke.",
              "shipyard", dur=4.3, tag="SHIPYARD", bg="assets/backgrounds/shipyard_elite.png"),
        enemy("excavator", "Excavator", "The two heaviest arms", "Excavator has the two heaviest arms in the game.",
              "mining", dur=4.3, tag="MINING GROUNDS", bg="assets/backgrounds/mining_grounds_elite.png"),
        enemy("detonator", "Detonator", "Spots you, then calls it in", "Detonator marks you with acid, sets you burning, then calls in the big one.",
              "mining", dur=4.6, tag="MINING GROUNDS", bg="assets/backgrounds/mining_grounds_elite.png"),
        enemy("archivist", "Archivist", "Grows with every swing", "Archivist's blade gets stronger every time it swings.",
              "archives", dur=4.3, tag="DATA ARCHIVES", bg="assets/backgrounds/data_archives_elite.png"),
        enemy("cryovault", "Cryovault", "Locks your parts in ice", "And Cryovault locks your parts in ice while its friends go to work.",
              "archives", dur=4.6, tag="DATA ARCHIVES", bg="assets/backgrounds/data_archives_elite.png"),
    ], "Six new elites, two on each front of my mech deckbuilder. Which one would you dodge on the map?")
    reel("bank", "lore-world", "The world of\nCollimators: Frontlines", [
        picture("assets/events/radio_silence.png", "Wars are fought with mechs",
                "In the future, nations agreed on one rule for war: fight it with piloted mechs.", dur=5.2),
        picture("assets/events/corrupted_signal.png", "Then Oros took Celene",
                "Then Celene's own defense network, an AI called Oros, took over the whole country in under a year.", dur=5.8),
        picture("assets/events/listening_post.png", "The United Nations of Arlo",
                "Everyone fighting it joined up as the United Nations of Arlo.", dur=4.4),
        picture("assets/warroom/room.png", "The Collimator Program",
                "Arlo started the Collimator Program: every nation's tech, focused like a beam on one point.", dur=5.6),
        enemy("bastion_front", "Collimators", "You are one of them", "Its pilots are the Collimators. You might be the last one.", "shipyard", dur=4.6),
        picture("assets/events/derelict_frame.png", "Oros doesn't waste pilots",
                "And Oros doesn't waste the ones who fall.", dur=4.0),
    ], "The story behind my mech deckbuilder, Collimators: Frontlines. Part 1 of 2.")
    reel("bank", "lore-bosses", "Every boss was\none of us", [
        picture("assets/warroom/memorial_wall.png", "Every boss was a pilot",
                "Every boss in Frontlines used to be a Collimator, a pilot like you.", dur=5.0),
        enemy("anchor", "Anchor", "Collimator Vasquez", "Anchor was Vasquez: a breach specialist, always first in to clear the way.",
              "shipyard", dur=5.4, bg=BOSS_BG["shipyard"]),
        enemy("bedrock", "Bedrock", "Collimator Hammond", "Bedrock was Hammond, who dug through anything. Not moving. Not today.",
              "mining", dur=5.4, bg=BOSS_BG["mining"]),
        enemy("cipher", "Cipher", "Collimator Chen", "Cipher was Chen, who studied every sortie, and has already read your last three.",
              "archives", dur=5.4, bg=BOSS_BG["archives"]),
        picture("assets/warroom/memorial_wall.png", "Copied again and again",
                "Oros corrupted them into AI and copies them, so you face them again and again. The Memorial Wall remembers every one.", dur=6.6),
    ], "Why do the bosses keep coming back? Part 2 of the story behind Collimators: Frontlines.")


if __name__ == "__main__":
    all_reels()
