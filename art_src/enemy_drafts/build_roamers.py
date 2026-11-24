"""Builds the roamer drafts (art_src/enemy_drafts/roamers/*.json) from ASCII grids and checks them.

    python art_src/enemy_drafts/build_roamers.py

Each grid letter is a part (legend), '.' an empty frame cell, ' ' no cell. A part's rotation is found
from its cells; give it as id@steps when the shape is symmetric but its link isn't (Field Medic Unit).
Checks: parts match their Refit Bay shapes, the frame is connected, weight classes fit, links reach.
"""
import json, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.join(REPO, "tools"))
from enemy_sheets import rot_cells, COMP  # noqa: E402

NOTE = "Claude's draft (2026-11-24), Proposed: from Frontlines Enemy Ideas - Roamers. Build it in Refit Bay's Enemies tab once vetted."
ORDER = ["up", "right", "down", "left"]; V = {"up": (-1, 0), "right": (0, 1), "down": (1, 0), "left": (0, -1)}

E = []
def enemy(id, name, tier, weight, grid, legend, heat, cards, targets, rhythm, why, role=None, links=None):
    E.append(dict(id=id, name=name, tier=tier, weight=weight, grid=grid, legend=legend, ai=dict(
        heat=heat, cards=cards, targets=targets, rhythm=rhythm, role=role, why=why), links=links or {}))

# ---- regulars ----
enemy("picket", "Picket", "regular", "general", [" F F", "F.F.", "RRR", " CC"],
      {"F": "flare_array", "R": "hv_rifle", "C": "capacitor_bank"},
      "careful", "status", "hardpoints", "afflict, assault", "Shocks a weapon, then EMPs it, and flares up when it's hurt. The baseline rifleman.")
enemy("hothead", "Hothead", "regular", "light", [" L", "TLA", "TLA", " L"],
      {"L": "heat_lance", "T": "thermal_core", "A": "afterburner"},
      "reckless", "damage", "focus", "assault, assault", "Runs hot on purpose: hits harder the hotter it gets, then burns itself out.")
enemy("jackknife", "Jackknife", "regular", "light", ["FF", "BF.", "BKK"],
      {"F": "fang_blade", "B": "blowout_vent", "K": "kill_switch"},
      "careful", "damage", "weakest", "combo, assault", "The finisher: ignores healthy parts and Executes anything already hurt.")
enemy("patchwork", "Patchwork", "regular", "medium", ["AA.", "AMRR", ".MR"],
      {"A": "autocannon", "M": "field_medic_unit@0", "R": "repair_drone_bay"},
      "careful", "damage", "random", "assault, recover", "Heals every turn. A slow grind alone, the one to kill first in a squad.",
      role="support", links={"M": ["A"]})
enemy("firebug", "Firebug", "regular", "general", ["F.F", "FFP", " PP", "E.E"],
      {"F": "firestorm", "P": "payload_converter", "E": "exhaust_fans"},
      "careful", "status", "spread", "afflict, combo", "Sets you on fire, fans it, then Detonates the Burn.")
enemy("reaver", "Reaver", "regular", "medium", ["SSS", "NNO", "NNO", "N"],
      {"S": "spiked_plating", "N": "neon_axe", "O": "overclock_shunt"},
      "reckless", "damage", "random", "assault, guard", "Wades in swinging; every hit on it costs you 6 back.")
enemy("lancer", "Lancer", "regular", "general", [" CUU", "CLL", " LL"],
      {"C": "coolant_loop", "U": "tactical_uplink", "L": "laser_drive"},
      "careful", "heavy", "hardpoints", "charge, assault", "Lines up Optical Pinpoint, and Overlay gets it past your cover.")
enemy("tick", "Tick", "regular", "general", ["II", "IIL", "NNLL"],
      {"I": "insulated_core", "L": "parasite_leech", "N": "nano_bots"},
      "careful", "status", "focus", "afflict, assault", "Latches onto one part and keeps eating it for three turns.")
enemy("bulwark", "Bulwark", "regular", "heavy", ["FFFF", "RBB", "RBB", "R"],
      {"F": "flak_wall", "B": "bulwark_frame@0", "R": "rampart_protocol"},
      "careful", "status", "random", "guard, assault", "A walking wall that buys time for whatever it's with.",
      role="guard", links={"B": ["F"]})
enemy("gnat", "Gnat", "regular", "light", ["P.P", " P", " AA"],
      {"P": "ricochet_pistols", "A": "afterburner"},
      "reckless", "damage", "random", "assault, assault", "Tiny and fast; lots of small random hits. Comes in threes.")
# ---- elites ----
enemy("hive_mother", "Hive Mother", "elite", "medium", ["SNS", "SNS", "MC.C", "M.C"],
      {"S": "swarm_hive", "N": "neural_link", "M": "field_medic_unit@0", "C": "chain_relay"},
      "careful", "status", "spread", "afflict, combo", "Releases a swarm that keeps stinging for turns and Chains its Acid across your parts.",
      links={"M": ["S"]})
enemy("duelist", "Duelist", "elite", "light", ["BB", "AR", "AR", "KR", "K"],
      {"B": "blink_drive", "A": "afterimage_emitter", "R": "plasma_rapier", "K": "kill_switch"},
      "careful", "damage", "strongest", "guard, assault", "Dodges the first two hits, parries the next, then lunges.")
enemy("sunburst", "Sunburst", "elite", "light", [" FF", "TNN", "TNNP", "  PP"],
      {"F": "feedback_loop", "T": "thermal_core", "N": "nova_cannon", "P": "pressure_regulator"},
      "reckless", "heavy", "spread", "charge, recover", "A glass cannon: charges a Nova that hits everything, itself included.")
enemy("juggernaut", "Juggernaut", "elite", "heavy", ["AALLL", "ASSS.", "TTTS"],
      {"A": "autocannon", "L": "last_stand_protocol", "S": "scatter_shot", "T": "juggernaut_treads"},
      "reckless", "damage", "focus", "assault, guard", "Ramps: each attack in a turn hits harder than the last. Final Order keeps it up one more turn.")
enemy("executioner", "Executioner", "elite", "general", [" T", "TRRRR", " TPWW", "  P W"],
      {"T": "targeting_computer", "R": "railspike", "P": "probability_engine", "W": "redundant_wiring"},
      "careful", "heavy", "weakest", "combo, assault", "Waits for a part to get low, then deletes it with Long Odds.")
enemy("thornback", "Thornback", "elite", "medium", ["SSSPPP", "MMMVVR", "    VR", "    VR"],
      {"S": "spiked_plating", "P": "polarity_inverter", "M": "mirror_plating", "V": "voltage_spike", "R": "reactive_plating"},
      "careful", "status", "random", "guard, afflict", "Punishes every hit: damage back, Shock back, and it hands you its statuses.",
      role="guard")
enemy("overseer", "Overseer", "elite", "medium", ["RHHAA", "RCCAFFF", "RC"],
      {"R": "hv_rifle", "H": "harmonic_amplifier", "A": "autocannon", "C": "coordinated_strike_suite", "F": "fire_control_relay"},
      "careful", "heavy", "focus", "combo, assault", "Links both guns and fires everything at once.",
      links={"H": ["R", "A"], "C": ["R", "A"], "F": ["R", "A"]})


def shape_steps(pid, cells, forced):
    mr = min(r for r, _ in cells); mc = min(c for _, c in cells)
    norm = sorted((r - mr, c - mc) for r, c in cells)
    for s in ([forced] if forced is not None else range(4)):
        if sorted(rot_cells(COMP[pid]["cells"], s)) == norm:
            return s, [mr, mc]
    raise SystemExit(f"{pid}: cells {norm} don't match its shape" + (f" at rotation {forced}" if forced is not None else ""))


def reached(letter, at, steps, pid):
    link = COMP[pid].get("link", {}); dirs = link.get("dirs") or ([link["dir"]] if link.get("dir") in ORDER else [])
    own = {p for p, l in at.items() if l == letter}; rows = max(r for r, _ in at) + 1; cols = max(c for _, c in at) + 1
    out = set()
    for d in dirs:
        dr, dc = V[ORDER[(ORDER.index(d) + steps) % 4]]
        for r, c in own:
            p = (r + dr, c + dc)
            while 0 <= p[0] < rows and 0 <= p[1] < cols:
                if p not in own and at.get(p, ".") != ".": out.add(at[p])
                if link.get("reach") != "vector": break
                p = (p[0] + dr, p[1] + dc)
    return out


def build(e):
    at = {}
    for r, row in enumerate(e["grid"]):
        for c, ch in enumerate(row):
            if ch != " ": at[(r, c)] = ch
    start = next(iter(at)); seen = {start}; todo = [start]
    while todo:
        r, c = todo.pop()
        for dr, dc in V.values():
            p = (r + dr, c + dc)
            if p in at and p not in seen: seen.add(p); todo.append(p)
    assert len(seen) == len(at), f"{e['id']}: frame isn't connected"
    comps, steps_of = [], {}
    for letter, spec in e["legend"].items():
        pid, _, forced = spec.partition("@")
        cells = [p for p, l in at.items() if l == letter]
        assert cells, f"{e['id']}: {letter} not in grid"
        steps, off = shape_steps(pid, cells, int(forced) if forced else None)
        wc = COMP[pid]["weight_class"]
        assert wc == "general" or wc == e["weight"], f"{e['id']}: {pid} is {wc}"
        steps_of[letter] = (steps, pid)
        comps.append({"id": pid, "offset": off, "rotation": steps})
    for letter, want in e["links"].items():
        got = reached(letter, at, *steps_of[letter])
        assert set(want) <= got, f"{e['id']}: {letter} reaches {got}, wants {want}"
    elite = e["tier"] == "elite"
    ai = {"slip": 0.3, "protocols": 0.7, "guard": 0.5}
    ai.update({k: v for k, v in e["ai"].items() if v and k != "why"}); ai["_why"] = e["ai"]["why"]
    return {"id": e["id"], "name": e["name"], "tier": e["tier"], "weight_class": e["weight"],
            "max_heat": 8 if elite else 6, "defeat_hp_fraction": 0.3 if elite else 0.4, "heat_check_timing": "end_of_turn",
            "ai": ai, "_note": NOTE, "cells": [list(p) for p in sorted(at)], "components": comps}


out = os.path.join(HERE, "roamers")
os.makedirs(out, exist_ok=True)
for e in E:
    m = build(e)
    with open(os.path.join(out, e["id"] + ".json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(m, f, indent=2)
    hp = sum(COMP[c["id"]]["hp"] for c in m["components"])
    empty = sum(1 for row in e["grid"] for ch in row if ch == ".")
    print(f"{e['name']:12} {e['tier']:7} {e['weight']:7} cells {len(m['cells']):2} (empty {empty})  parts {hp} HP")
