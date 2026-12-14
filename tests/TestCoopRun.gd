class_name TestCoopRun
extends RefCounted
## Co-op runs (Phase 21.4): pilots' own mechs, scraps, salvage, shops and
## stops; the team's map, events and votes; revival after a won fight; more
## enemies in the fights; saves with every pilot.

static func _mission() -> Dictionary:
	var missions: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/missions.json"))["missions"]
	var m: Dictionary = missions["assault"].duplicate(true)
	m["id"] = "assault"
	return m

static func _location() -> Dictionary:
	var all: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/sectors.json"))["locations"]
	return all[0]

static func _mech() -> MechData:
	return DataLoader.load_mech_from_file("res://tests/fixtures/bastion_classic.json")

static func _run(n: int, seed_value: int = 11) -> RunData:
	var run := RunData.new(_location(), _mech(), seed_value, _mission())
	for i in range(1, n):
		run.add_pilot(_mech(), 100 + i, "P%d" % (i + 1))
	return run

static func run_all(t: TestContext) -> void:
	t.group("Co-op: joining from Steam's launch arguments")
	t.assert_eq(CoopTransport.launch_lobby(PackedStringArray(["--path", ".", "+connect_lobby", "109775241021394611"])), 109775241021394611, "an invite accepted with the game closed names its lobby")
	t.assert_eq(CoopTransport.launch_lobby(PackedStringArray(["+connect_lobby"])), 0, "no id: no lobby")
	t.assert_eq(CoopTransport.launch_lobby(PackedStringArray(["--headless"])), 0, "a normal launch: no lobby")
	t.group("Co-op runs: pilots and their own state")
	var solo := RunData.new(_location(), _mech(), 11, _mission())
	t.assert_true(not solo.coop() and solo.pilot_count() == 1, "a solo run has one pilot")
	var run := _run(3)
	t.assert_eq(run.pilot_count(), 3, "three pilots")
	t.assert_true(run.pilot_mechs()[0] != run.pilot_mechs()[1], "each has their own mech")
	run.as_pilot(1, func(): run.add_scraps(40))
	t.assert_eq([run.pilot(0).scraps, run.pilot(1).scraps, run.pilot(2).scraps], [0, 40, 0], "scraps are each pilot's own")
	t.assert_eq(run.scraps, 0, "the active pilot (home) is untouched by another's")
	t.assert_eq(run.pilot_name(1), "P2", "pilots have names")
	var rolls := []
	for k in range(3):
		rolls.append(run.as_pilot(k, func(): return run.rng.randi()))
	t.assert_true(rolls[0] != rolls[1] and rolls[1] != rolls[2], "each pilot rolls from their own stream")
	var solo_roll := solo.rng.randi()
	t.assert_eq(rolls[0], solo_roll, "pilot 1's stream is the solo run's")

	t.group("Co-op scaling: per tier HP and damage")
	Balance.set_value("coop", "boss_hp_per_pilot", 0.5)
	Balance.set_value("coop", "boss_damage_per_pilot", 0.8)
	var load_m := func(id: String) -> MechData: return DataLoader.load_mech_from_file("res://data/mechs/%s.json" % id)
	var boss: MechData = load_m.call("anchor")
	var reg: MechData = load_m.call("scrap_warden")
	var boss_hp := boss.max_hp()
	var reg_hp := reg.max_hp()
	var hit := func(m: MechData) -> int:
		for c in m.components:
			for card in c.cards:
				if card.damage_max > 0:
					return card.damage_max
		return 0
	var boss_dmg: int = hit.call(boss)
	var reg_dmg: int = hit.call(reg)
	CoopScaling.apply_to_enemies([boss, reg], 3)
	t.assert_true(abs(boss.max_hp() - boss_hp * 2.0) <= boss.components.size(), "a boss with 3 pilots: +50%% HP per extra pilot (%d -> %d)" % [boss_hp, boss.max_hp()])
	t.assert_true(abs(reg.max_hp() - reg_hp * 1.3) <= reg.components.size(), "a regular keeps the shared hp_per_pilot")
	t.assert_eq(hit.call(boss), roundi(boss_dmg * 2.6), "the boss's cards hit x2.6, on the card itself (faces and intents show it)")
	t.assert_eq(hit.call(reg), reg_dmg, "a regular's damage is untouched (no regular_damage_per_pilot)")
	var rebuilt := FightRecord.mech_from_dict(FightRecord.mech_to_dict(boss))
	t.assert_eq(hit.call(rebuilt), hit.call(boss), "a fight record rebuilds the boss with the same damage")
	Balance.data()["coop"].erase("boss_hp_per_pilot")
	Balance.data()["coop"].erase("boss_damage_per_pilot")

	t.group("Co-op fights: the last pilot going down mid-turn")
	var dn := _run(2, 23)
	dn.choose_node(dn.available_nodes()[0])
	dn.phase = RunData.PHASE_FIGHT
	var cm := CoopFight.build(dn, 0, true, [])
	cm.apply({"type": "end_turn", "pilot": 1})
	t.assert_eq(cm.phase, CombatManager.Phase.PLAYER_TURN, "one pilot done: the others still to move")
	for c in cm.players()[0].components: # the other one goes down before ending their turn (their own backlash, say)
		c.current_hp = 0
		c.destroyed = true
	var turn := cm.turn_number
	cm.apply({"type": "vent", "pilot": 0})
	t.assert_true(cm.turn_number > turn or cm.is_game_over(), "the enemies go: nobody is left to end the turn")

	t.group("Co-op runs: fights")
	var f := _run(2, 21)
	var node: int = f.available_nodes()[0]
	t.assert_true(f.choose_node(node), "the team goes to a stop")
	f.current_node()["kind"] = RunMap.KIND_FIGHT
	f.phase = RunData.PHASE_FIGHT
	f._set_fight_enemies(node, ["scrap_warden"])
	var enemies := f.encounter_enemies()
	t.assert_eq(enemies.size() + f.fight_reserve.size(), 2, "two pilots: one more enemy than solo")
	var solo_hp := DataLoader.load_mech_from_file("res://data/mechs/scrap_warden.json").max_hp()
	t.assert_true(enemies[0].max_hp() > solo_hp, "and more HP")
	var p1 := f.pilot_mechs()[1]
	for c in p1.components:
		c.current_hp = 0
		c.destroyed = true
	var s0 := RunStats.new()
	s0.add("cards_played", 5)
	var s1 := RunStats.new()
	s1.add("cards_played", 3)
	f.fight_won(s0, [s0, s1])
	t.assert_eq(f.phase, RunData.PHASE_REWARD, "a won fight goes to salvage")
	t.assert_true(not p1.is_defeated(), "a downed pilot is back after the fight")
	t.assert_true(p1.components.all(func(c): return not c.destroyed and c.current_hp == maxi(1, ceili(c.max_hp * 0.1))), "every part at 10% of its HP")
	t.assert_true(not f.pilot(0).reward.is_empty() and not f.pilot(1).reward.is_empty(), "each pilot gets their own salvage")
	t.assert_true(f.pilot(0).scraps > 0 and f.pilot(1).scraps > 0, "and their own scraps")
	t.assert_eq([f.pilot(0).stats.get_stat("cards_played"), f.pilot(1).stats.get_stat("cards_played")], [5, 3], "each pilot's fight stats are their own")
	f.finish_reward()
	t.assert_eq(f.phase, RunData.PHASE_REWARD, "the team waits until every pilot is done")
	t.assert_true(f.pilot_ready(0) and not f.pilot_ready(1), "pilot 1 is ready, pilot 2 isn't")
	f.as_pilot(1, func(): f.finish_reward())
	t.assert_true(f.phase != RunData.PHASE_REWARD, "once both are, the team moves on")
	t.assert_true(not f.pilot_ready(0) and not f.pilot_ready(1), "and nobody is ready at the next stop yet")

	t.group("Co-op runs: events and votes")
	var ev := _run(2, 34)
	ev.current_node_id = ev.available_nodes()[0]
	ev.phase = RunData.PHASE_EVENT
	ev.event = {"id": "derelict_frame", "resolved": false, "result": "", "step": ""}
	var take := -1
	for v in RunEvents.visible_choices(ev):
		if int(v["choice"].get("outcome", {}).get("scraps", 0)) > 0:
			take = v["index"]
	var r := ev.vote_event({0: take, 1: take})
	t.assert_true(not r["rolled"] and r["choice"] == take, "a unanimous vote goes without a roll")
	t.assert_true(ev.pilot(0).scraps == 50 and ev.pilot(1).scraps == 50, "the outcome lands on every pilot")
	t.assert_eq(ev.next_fight.size(), 1, "a next-fight effect is the team's, once")
	t.assert_true("P2" in r["text"], "the result names each pilot's share")
	var counts := {}
	var team := RandomNumberGenerator.new()
	team.seed = 5
	for i in range(200):
		var g := GroupVote.resolve({0: "a", 1: "b", 2: "a"}, team)
		counts[g["choice"]] = int(counts.get(g["choice"], 0)) + 1
	t.assert_true(counts.get("a", 0) > 60 and counts.get("b", 0) > 60, "a split vote rolls between the options picked, evenly")
	var mv := _run(2, 40)
	var nodes := mv.available_nodes()
	var mr := mv.vote_node({0: nodes[0], 1: nodes[-1]})
	t.assert_eq(mv.current_node_id, int(mr["choice"]), "the map vote takes the team there")
	var mv2 := _run(2, 40)
	t.assert_eq(int(mv2.vote_node({0: nodes[0], 1: nodes[-1]})["choice"]), int(mr["choice"]), "the same on every machine")

	t.group("Co-op runs: shops, bays, refits")
	var sh := _run(2, 50)
	sh.current_node_id = sh.available_nodes()[0]
	sh.current_node()["kind"] = RunMap.KIND_SHOP
	sh.phase = RunData.PHASE_SHOP
	sh.each_pilot(func(): sh._stock_shop())
	t.assert_true(not sh.pilot(0).shop.is_empty() and not sh.pilot(1).shop.is_empty(), "every pilot has a bay's stock of their own")
	sh.leave_shop()
	t.assert_eq(sh.phase, RunData.PHASE_SHOP, "leaving the bay waits for the others")
	sh.as_pilot(1, func(): sh.leave_shop())
	t.assert_true(sh.phase != RunData.PHASE_SHOP, "and moves on when all have left")
	var rp := _run(2, 51)
	rp.current_node_id = rp.available_nodes()[0]
	rp._open_repair()
	t.assert_true(rp.pilot(0).repair_pool > 0 and rp.pilot(1).repair_pool > 0, "a repair bay gives every pilot a pool")
	t.assert_true(not rp.orders_pending(), "no orders: nothing pending")
	rp.as_pilot(1, func(): rp.orders = {"chosen": ""})
	t.assert_true(rp.orders_pending(), "one pilot's orders hold up the team")

	t.group("Co-op runs: deployment orders")
	var od := _run(2, 52)
	od.as_pilot(1, func():
		od.orders = {"offer": ["unmapped_route"], "chosen": "", "steps": []}
		DeploymentOrders.choose(od, "unmapped_route"))
	var map_before := od.map
	t.assert_true(od.map == map_before and od.team_map_odds.is_empty(), "a pilot's route order leaves the team's map alone on their own machine")
	t.assert_true(not od.pilot_orders_in(0), "a pilot with no route order changes nothing")
	t.assert_true(od.pilot_orders_in(1), "once that pilot's orders reach the team, the map is rebuilt for everyone")
	t.assert_true(od.map != map_before and not od.team_map_odds.is_empty(), "with their odds")
	var od_back := RunSave.from_dict(JSON.parse_string(JSON.stringify(RunSave.to_dict(od))), _location(), _mission())
	t.assert_eq(od_back.map.nodes.map(func(n): return n["kind"]), od.map.nodes.map(func(n): return n["kind"]), "a save rebuilds the same team map")
	var rf := _run(2, 53)
	rf.as_pilot(1, func():
		rf.orders = {"offer": ["requisition"], "chosen": "requisition", "steps": []}
		DeploymentOrders._maybe_open_refit(rf))
	t.assert_eq(rf.phase, RunData.PHASE_MAP, "a parts order leaves the team on the map")
	t.assert_eq(rf.stop_phase(), RunData.PHASE_MAP, "the other pilots stay there")
	t.assert_eq(rf.as_pilot(1, rf.stop_phase), RunData.PHASE_REFIT, "while that pilot has a refit of their own")
	t.assert_true(rf.pilot_orders_pending(1), "which counts as their orders until it's done")
	var opts := rf.available_nodes()
	t.assert_true(rf.as_pilot(1, rf.finish_refit), "the refit finishes")
	t.assert_true(not rf.pilot_orders_pending(1) and rf.phase == RunData.PHASE_MAP, "and that pilot is back with the team on the map")
	rf.vote_node({0: opts[0], 1: opts[0]})
	t.assert_eq(rf.current_node_id, opts[0], "then the team moves")

	t.group("Co-op runs: saves")
	var sv := _run(3, 60)
	sv.as_pilot(2, func(): sv.add_scraps(77))
	sv.pilots[1].ready = true
	sv.pilot_mechs()[1].components[0].current_hp = 3
	var d := RunSave.to_dict(sv)
	var back := RunSave.from_dict(JSON.parse_string(JSON.stringify(d)), _location(), _mission())
	t.assert_eq(back.pilot_count(), 3, "a co-op save keeps every pilot")
	t.assert_eq(back.pilot(2).scraps, 77, "with their scraps")
	t.assert_eq(back.pilot_mechs()[1].components[0].current_hp, 3, "their mech's damage")
	t.assert_true(back.pilot_ready(1), "and who's ready")
	t.assert_eq([back.pilots[1].id, back.pilot_name(1)], [101, "P2"], "and who they are")
	t.assert_eq(back.as_pilot(2, func(): return back.rng.randi()), sv.as_pilot(2, func(): return sv.rng.randi()), "their dice carry on where they were")
	t.assert_true(not RunSave.to_dict(solo).has("pilots"), "a solo save is as it was")

	t.group("Co-op runs: Deployed mechs")
	var prof = load("res://scripts/run/Profile.gd").new()
	prof.saving_off = true
	prof.deploy("redline", 555, "Host")
	t.assert_true(prof.is_deployed("redline") and not prof.is_deployed("bastion"), "a mech in a co-op run is Deployed, the others free")
	t.assert_eq(prof.deployed_with(555), ["redline"], "with that host's group")
	prof.release("redline")
	t.assert_true(not prof.is_deployed("redline"), "released when the run ends or the host lets the pilot go")
	prof.free()
