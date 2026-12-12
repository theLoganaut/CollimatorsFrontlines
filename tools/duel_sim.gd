extends "res://tools/balance_sim.gd"
## Duel sim: a fresh pilot mech (full HP, starting kit) against each enemy
## on its own, played by the balance sim's smart bot. Unlike the run sim,
## nothing carries over between fights, so each enemy gets a number of its
## own: how often the player wins, in how many turns, and how much the
## enemy deals a fight and a turn. Grouped by tier (regular / elite / boss,
## from data/sectors.json).
## Usage: Godot --headless --path . -s tools/duel_sim.gd -- [fights per enemy, default 100]
##        [--pilot=bastion] [--mech=<id>.<key>=<v> ...] [--set=section.key=value ...] [--only=a,b]
##        [--bot=smart|focused|casual] [--verbose]  (--only=a+b runs a squad)
##        [--pilots=N (co-op: N copies of the pilot mech fight together, each played by the bot)]

var _only: Array = []
var _bot := "smart"
var _verbose := false
var _pilots := 1

func _initialize() -> void:
	super._initialize()
	N = 100
	for a in OS.get_cmdline_user_args():
		if a.is_valid_int():
			N = int(a)
		elif a.begins_with("--only="):
			_only = Array(a.trim_prefix("--only=").split(",", false))
		elif a == "--verbose":
			_verbose = true # turn by turn, first fight of each enemy
		elif a.begins_with("--bot="):
			_bot = a.trim_prefix("--bot=")
		elif a.begins_with("--pilots="):
			_pilots = clampi(int(a.trim_prefix("--pilots=")), 1, 4)

func _run() -> void:
	casual = _bot == "casual"
	smart = _bot == "smart"
	builder = false
	var sectors = JSON.parse_string(FileAccess.get_file_as_string("res://data/sectors.json"))["locations"]
	var tiers := {}
	var regs_of := {} # enemy id -> its location's regulars (co-op extras)
	for loc in sectors:
		for id in loc["regulars"] + loc["elites"] + [loc["boss"]]:
			regs_of[id] = loc["regulars"]
		for id in loc["regulars"]:
			tiers[id] = "regular"
		for id in loc["elites"]:
			tiers[id] = "elite"
		tiers[loc["boss"]] = "boss"
	print("Duels: %d fights each, fresh %s%s, %s bot%s" % [N, pilot, (" ×%d pilots" % _pilots) if _pilots > 1 else "", _bot, ("; " + ", ".join(_overrides)) if not _overrides.is_empty() else ""])
	print("tier|enemy|player won|turns|player dmg taken|enemy dealt/fight|enemy dealt/turn|player parts lost")
	for tier in ["regular", "elite", "boss"]:
		var ids: Array = tiers.keys().filter(func(k): return tiers[k] == tier)
		ids.sort()
		if tier == "regular":
			ids.append_array(_only.filter(func(o): return o.contains("+"))) # a squad: a+b
		for id in ids:
			if not _only.is_empty() and not _only.has(id):
				continue
			var won := 0
			var turns_sum := 0
			var taken := 0
			var dealt_sum := 0
			var lost := 0
			for i in range(N):
				var p := DataLoader.load_mech_from_file("res://data/mechs/%s.json" % pilot)
				var ws: Array[MechData] = []
				var enc := CoopScaling.encounter(Array(id.split("+")), _pilots, tier == "boss", regs_of.get(id.split("+")[0], []), i + seed_start, tier == "elite")
				for one in enc["enemies"]:
					ws.append(DataLoader.load_mech_from_file("res://data/mechs/%s.json" % one))
				var reserve: Array[MechData] = []
				for one in enc["reserve"]:
					reserve.append(DataLoader.load_mech_from_file("res://data/mechs/%s.json" % one))
				_apply_mech_overrides(ws)
				CoopScaling.apply_to_enemies(ws + reserve, _pilots)
				var cm := CombatManager.new(p, ws, 7919 * (i + seed_start))
				var team: Array[MechData] = [p]
				for k in range(1, _pilots):
					team.append(DataLoader.load_mech_from_file("res://data/mechs/%s.json" % pilot))
					cm.add_pilot(team[k])
				cm.reserve = reserve
				var dealt := {"d": 0}
				cm.enemy_action.connect(func(e): dealt["d"] += int(e["damage"]))
				var loud := _verbose and i == 0
				if loud:
					cm.card_played.connect(func(m, c): print("   %s plays %s" % [m.name, c.name]))
					cm.ai_note.connect(func(_m, t): print("   note: " + t))
					cm.enemy_action.connect(func(e): print("   enemy: %s" % str(e).left(200)))
					cm.passive_triggered.connect(func(m, c): print("   passive: %s %s" % [m.name, c.name]))
				cm.start_combat()
				var turns := 0
				while not cm.is_game_over() and turns < 40:
					turns += 1
					if loud:
						print(" turn %d: you %d HP %d heat | %s" % [turns, p.current_hp(), p.current_heat, " || ".join(ws.map(func(w): return _describe(w)))])
						var plan_names: Array[String] = []
						for st in cm.enemy_plans.get(ws[0], []):
							plan_names.append((st["card"] as CardData).name)
						print("   plan (%s): %s" % [cm.enemy_theme.get(ws[0], "?"), ", ".join(plan_names)])
					for k in range(team.size()):
						if cm.is_game_over() or cm.phase != CombatManager.Phase.PLAYER_TURN or cm.pilot_done(k):
							continue
						cm.as_pilot(k, func(): _player_turn(cm, team[k], ws))
						if not cm.is_game_over() and cm.phase == CombatManager.Phase.PLAYER_TURN and not cm.pilot_done(k):
							cm.apply({"type": "end_turn", "pilot": k})
				won += 1 if cm.result == CombatManager.Result.WIN else 0
				turns_sum += turns
				for k in range(team.size()):
					taken += cm.pilot_stats(k).get_stat("damage_taken")
				dealt_sum += int(dealt["d"])
				for m in team:
					lost += m.components.filter(func(c): return c.destroyed).size()
			print("%s|%s|%.0f%%|%.1f|%.0f|%.0f|%.1f|%.2f" % [tier, id, 100.0 * won / N, float(turns_sum) / N,
				float(taken) / N, float(dealt_sum) / N, float(dealt_sum) / maxf(1.0, turns_sum), float(lost) / N])

static func _describe(w: MechData) -> String:
	var parts: Array[String] = []
	for c in w.components:
		var st: Array[String] = []
		for x in c.statuses:
			st.append("%s%d" % [x.status, x.stacks])
		parts.append("%s %d%s" % [c.name, c.current_hp, "" if st.is_empty() else " " + ",".join(st)])
	return "%s | heat %d deflect %d absorb %d" % [", ".join(parts), w.current_heat, w.mech_status_stacks("deflect"), w.mech_status_stacks("absorb")]
