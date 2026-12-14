class_name TestCoop
extends RefCounted
## Co-op combat (Frontlines Co-op, Phase 21.2): 1 to 4 pilots in one fight.
## Each pilot has their own Heat, hand and spent cards; turns are taken
## together (the enemies go once every pilot has ended); support cards can go
## on a partner's part; each pilot has their own analyzed part; a downed
## pilot sits the fight out and it's lost only when every pilot is down;
## enemies spread over the pilots; a co-op fight replays from its log.

static func run_all(t: TestContext) -> void:
	_turns_together(t)
	_aim_while_partner_attacks(t)
	_own_hands(t)
	_support(t)
	_analysis_per_pilot(t)
	_downed(t)
	_targets_spread(t)
	_replays(t)
	_four_pilots(t)
	_record(t)
	_scaling(t)
	_reinforcements(t)

static func _mech(id: String) -> MechData:
	return DataLoader.load_mech_from_file("res://data/mechs/%s.json" % id)

static func _fight(pilots: Array, foes: Array, seed_value: int) -> CombatManager:
	var ws: Array[MechData] = []
	for id in foes:
		ws.append(_mech(id))
	var cm := CombatManager.new(_mech(pilots[0]), ws, seed_value)
	for i in range(1, pilots.size()):
		cm.add_pilot(_mech(pilots[i]))
	cm.start_combat()
	return cm

## Plays every affordable card for `seat` (attacks at the first living
## enemy part), then ends that pilot's turn.
static func _play_turn(cm: CombatManager, seat: int) -> void:
	cm.as_pilot(seat, func():
		var p := cm.player_mech
		for card in cm.hand_cards():
			if not cm.is_player_turn():
				break
			if not cm.can_play(card) or p.current_heat + cm.effective_cost(card) > p.heat_capacity() or card.protocol() != "":
				continue
			var cmd := cm.play_command(card)
			if card.is_attack():
				var foes := cm.living_enemies()
				if foes.is_empty() or foes[0].non_destroyed_components().is_empty():
					break
				cmd = cm.play_command(card, foes[0], foes[0].non_destroyed_components()[0])
			cm.apply(cmd))
	if not cm.is_game_over() and cm.phase == CombatManager.Phase.PLAYER_TURN:
		cm.apply({"type": "end_turn", "pilot": seat})

static func _drive(cm: CombatManager, turns: int = 25) -> void:
	while not cm.is_game_over() and cm.turn_number <= turns:
		for i in range(cm.pilot_count()):
			if cm.is_game_over() or cm.phase != CombatManager.Phase.PLAYER_TURN:
				break
			if not cm.pilot_done(i):
				_play_turn(cm, i)

static func _snapshot(cm: CombatManager) -> String:
	var out := PackedStringArray(["r%d t%d rng %s" % [cm.result, cm.turn_number, cm.rng.state]])
	for m in cm.players() + cm.enemies:
		out.append("%s h%d" % [m.id, m.current_heat])
		for c in m.components:
			out.append("%s:%d%s%s" % [c.id, c.current_hp, "D" if c.destroyed else "", ",".join(c.statuses.map(func(s): return "%s%d" % [s.status, s.stacks]))])
	return " ".join(out)

## A partner's attack playing out (paced, on screen) doesn't take the turn
## from the others: they can aim and send a card (turn_open, can_play while
## busy); it's played once the attack is done (is_player_turn stays strict).
static func _aim_while_partner_attacks(t: TestContext) -> void:
	t.group("co-op: aiming while a partner's attack plays out")
	var cm := _fight(["bastion", "redline"], ["scrap_warden", "needle_drone"], 5)
	var atk: CardData = cm.as_pilot(1, func(): return cm.hand_cards().filter(func(c): return c.is_attack() and cm.can_play(c))[0])
	var foe: MechData = cm.living_enemies()[0]
	var cmd: Dictionary = cm.as_pilot(1, func(): return cm.play_command(atk, foe, foe.non_destroyed_components()[0]))
	cmd["pilot"] = 1
	cmd["paced"] = true
	t.assert_true(cm.apply(cmd).get("ok", false), "pilot 1's attack starts, paced")
	t.assert_true(cm.has_pending_attack() and cm.attack_seat() == 1, "the pending attack is pilot 1's")
	var mine: CardData = cm.as_pilot(0, func(): return cm.hand_cards().filter(func(c): return c.is_attack())[0])
	t.assert_true(cm.as_pilot(0, func(): return not cm.is_player_turn() and cm.turn_open()), "pilot 0: not their move yet, but their turn is open")
	t.assert_true(cm.as_pilot(0, func(): return not cm.can_play(mine) and cm.can_play(mine, true)), "pilot 0 can aim a card while it plays out")
	cm.finish_attack()
	t.assert_true(cm.as_pilot(0, func(): return cm.is_player_turn() and cm.can_play(mine)), "once it's done, pilot 0 plays")
	var solo := CombatManager.new(_mech("bastion"), [_mech("scrap_warden")] as Array[MechData], 1)
	solo.start_combat()
	var s_atk: CardData = solo.hand_cards().filter(func(c): return c.is_attack() and solo.can_play(c))[0]
	var s_foe: MechData = solo.living_enemies()[0]
	solo.apply(solo.play_command(s_atk, s_foe, s_foe.non_destroyed_components()[0]).merged({"paced": true}))
	t.assert_true(solo.has_pending_attack() and not solo.turn_open(), "solo: an attack playing out still holds the turn")

static func _turns_together(t: TestContext) -> void:
	t.group("co-op: turns taken together")
	var cm := _fight(["bastion", "redline"], ["scrap_warden", "needle_drone"], 5)
	t.assert_eq(cm.pilot_count(), 2, "two pilots")
	t.assert_true(cm.coop(), "a co-op fight")
	t.assert_eq(cm.players()[1].id, "redline", "the second seat flies the Redline")
	cm.apply({"type": "end_turn", "pilot": 0})
	t.assert_eq(cm.phase, CombatManager.Phase.PLAYER_TURN, "one pilot ending doesn't start the enemy turn")
	t.assert_true(cm.pilot_done(0) and not cm.pilot_done(1), "pilot 0 is done, pilot 1 isn't")
	t.assert_true(not cm.apply({"type": "end_turn", "pilot": 0})["ok"], "a pilot can't end twice")
	cm.apply({"type": "end_turn", "pilot": 1})
	t.assert_eq(cm.turn_number, 2, "once both have ended, the enemies go and the next round starts")
	t.assert_true(not cm.pilot_done(0) and not cm.pilot_done(1), "a new round: both can act again")
	t.assert_eq(cm.active_seat(), 0, "the home seat is back between calls")

static func _own_hands(t: TestContext) -> void:
	t.group("co-op: each pilot's own hand and Heat")
	var cm := _fight(["bastion", "bastion"], ["scrap_warden"], 9)
	var a: MechData = cm.players()[0]
	var b: MechData = cm.players()[1]
	var card: CardData = null
	for c in cm.hand_cards():
		if c.is_attack() and cm.can_play(c):
			card = c
			break
	var foe: MechData = cm.enemies[0]
	var key := CombatManager.card_key(card)
	var h0 := a.current_heat
	var r := cm.apply({"type": "play", "card": key, "target": [1, foe.non_destroyed_components()[0].id], "pilot": 0})
	t.assert_true(r["ok"], "pilot 0 plays an attack")
	t.assert_true(a.current_heat > h0 or card.heat_cost <= 0, "pilot 0 pays its Heat")
	t.assert_eq(b.current_heat, 0, "pilot 1's Heat is untouched")
	t.assert_true(not cm.apply({"type": "play", "card": key, "target": [1, foe.non_destroyed_components()[0].id], "pilot": 0})["ok"], "pilot 0 can't play that card again this turn")
	var r2 := cm.apply({"type": "play", "card": key, "target": [1, foe.non_destroyed_components()[0].id], "pilot": 1})
	t.assert_true(r2["ok"], "pilot 1's own copy of the same part's card is still theirs to play")
	t.assert_true(b.current_heat > 0 or card.heat_cost <= 0, "pilot 1 pays their own Heat")
	t.assert_true(not cm.apply({"type": "end_turn", "pilot": 4})["ok"], "a seat that doesn't exist is refused")

## The first support card in the library, on a part added to `mech`.
static func _support_part(mech: MechData) -> ComponentData:
	for id in ComponentLibrary.all_ids():
		var comp := ComponentLibrary.make(id)
		for c in comp.cards:
			if c.can_support() and not c.statuses.any(func(s): return s.status in ["disabled", "offline"]):
				comp.set_instance_id("support_test")
				mech.components.append(comp)
				for card in comp.cards:
					card.owner_component_id = comp.id
				return comp
	return null

static func _support(t: TestContext) -> void:
	t.group("co-op: support cards on a partner")
	var any := false
	for id in ComponentLibrary.all_ids():
		for c in ComponentLibrary.make(id).cards:
			if c.can_support():
				any = true
	t.assert_true(any, "the library has support cards")
	var ws: Array[MechData] = [_mech("scrap_warden")]
	var p0 := _mech("bastion")
	var part := _support_part(p0)
	var cm := CombatManager.new(p0, ws, 13)
	var p1 := _mech("jackal")
	cm.add_pilot(p1)
	cm.start_combat()
	var card: CardData = null
	for c in part.cards:
		if c.can_support():
			card = c
	t.assert_true(card != null, "the test part has a support card (%s)" % (card.name if card != null else "-"))
	t.assert_true(cm.can_support(card), "it can go on a partner")
	var ally_part: ComponentData = p1.non_destroyed_components()[0]
	ally_part.current_hp = maxi(1, ally_part.max_hp - 10)
	var before_ally := _support_state(p1, ally_part)
	var before_own := _support_state(p0, part)
	var r := cm.apply(cm.support_command(card, 1, ally_part))
	t.assert_true(r["ok"], "the support play goes through")
	t.assert_true(_support_state(p1, ally_part) != before_ally, "the partner's part (or mech) took the effect")
	t.assert_eq(_support_state(p0, part), before_own, "the player's own side didn't")
	t.assert_true(cm.is_spent(card), "the card is spent")
	var cm2 := _fight(["bastion", "jackal"], ["scrap_warden"], 13)
	var attack: CardData = cm2.hand_cards().filter(func(c): return c.is_attack())[0]
	t.assert_true(not attack.can_support(), "an attack card isn't a support card")
	t.assert_true(not cm2.apply(cm2.support_command(attack, 1, cm2.players()[1].components[0]))["ok"], "an attack can't be played on a partner")
	var solo := CombatManager.new(_mech("bastion"), [_mech("scrap_warden")] as Array[MechData], 1)
	solo.start_combat()
	t.assert_true(not solo.can_support(card), "no partner, no support play")

static func _support_state(m: MechData, c: ComponentData) -> String:
	return "%d %s %s" % [c.current_hp, ",".join(c.statuses.map(func(s): return "%s%d" % [s.status, s.stacks])),
		",".join(m.mech_statuses.map(func(s): return "%s%d" % [s.status, s.stacks]))]

static func _analysis_per_pilot(t: TestContext) -> void:
	t.group("co-op: an analyzed part for each pilot")
	Balance.set_value("analysis", "enabled", true)
	Balance.set_value("analysis", "damage_mult", 1.5)
	var differ := false
	for s in range(1, 30):
		var cm := _fight(["bastion", "jackal"], ["scrap_warden", "needle_drone", "rivet_brute"], s)
		var a0: Array = cm.analyzed.values()
		var a1: Array = cm.as_pilot(1, func(): return cm.analyzed.values())
		if s == 1:
			t.assert_true(a0.size() == 1 and a1.size() == 1, "each pilot has one analyzed part")
		var flagged := 0
		for w in cm.enemies:
			for c in w.components:
				if c.analyzed:
					flagged += 1
		if flagged != 1 or not (a0[0] as ComponentData).analyzed:
			t.assert_true(false, "seed %d: only the home pilot's part is marked" % s)
		if a0 != a1:
			differ = true
			t.assert_true(cm.as_pilot(1, func(): return (a1[0] as ComponentData).analyzed and not (a0[0] as ComponentData).analyzed),
				"as pilot 1, their own part carries the mark")
	t.assert_true(differ, "pilots' analyzed parts can differ")
	Balance.set_value("analysis", "enabled", false)

## Destroys every hardpoint of `m` (downed).
static func _down(m: MechData) -> void:
	for c in m.components:
		if c.category == ComponentData.CATEGORY_HARDPOINT:
			c.apply_damage(c.current_hp)

static func _downed(t: TestContext) -> void:
	t.group("co-op: downed, and lost only when all are down")
	var cm := _fight(["bastion", "redline"], ["scrap_warden"], 17)
	_down(cm.players()[0])
	cm.apply({"type": "end_turn", "pilot": 1})
	t.assert_eq(cm.result, CombatManager.Result.NONE, "one pilot down: the fight goes on")
	t.assert_eq(cm.turn_number, 2, "a downed pilot doesn't hold up the round")
	t.assert_true(cm.pilot_done(0), "the downed pilot sits it out")
	t.assert_true(not cm.apply({"type": "end_turn", "pilot": 0})["ok"], "the downed pilot can't act")
	t.assert_eq(cm.enemy_target.get(cm.enemies[0], -1), 1, "enemies go after the pilot still standing")
	_down(cm.players()[1])
	cm.apply({"type": "end_turn", "pilot": 1})
	t.assert_eq(cm.result, CombatManager.Result.LOSE, "every pilot down: the fight is lost")

static func _targets_spread(t: TestContext) -> void:
	t.group("co-op: enemies spread over the pilots")
	var seen := {}
	for s in range(1, 8):
		var cm := _fight(["bastion", "bastion", "jackal", "redline"], ["scrap_warden", "needle_drone", "rivet_brute"], s)
		for w in cm.enemies:
			seen[cm.enemy_target[w]] = true
	t.assert_true(seen.size() >= 3, "across fights, enemies go after several pilots (%d)" % seen.size())
	var cm := _fight(["bastion", "redline"], ["scrap_warden", "needle_drone"], 3)
	var ok := true
	for w in cm.enemies:
		var aimed := cm.enemy_target[w] as int
		for step in cm.enemy_plans.get(w, []):
			var tg = step.get("target", null)
			if tg != null and cm.seat_of_part(tg) != aimed:
				ok = false
	t.assert_true(ok, "each enemy's planned targets are on the pilot it's after")

static func _replays(t: TestContext) -> void:
	t.group("co-op: replay")
	for setup in [[["bastion", "redline"], ["caustic_engine", "needle_drone"], 3], [["jackal", "bastion", "redline"], ["anchor"], 5]]:
		var live := _fight(setup[0], setup[1], setup[2])
		_drive(live)
		t.assert_true(live.command_log.size() > 4, "%d pilots: the fight logged commands" % setup[0].size())
		t.assert_true(live.command_log.any(func(c): return int(c.get("pilot", 0)) > 0), "commands name their pilot")
		var again := _fight(setup[0], setup[1], setup[2])
		again.replay(live.command_log)
		t.assert_eq(_snapshot(again), _snapshot(live), "%d pilots vs %s: the log replays the same fight" % [setup[0].size(), ", ".join(setup[1])])

static func _four_pilots(t: TestContext) -> void:
	t.group("co-op: four pilots")
	var cm := _fight(["bastion", "redline", "jackal", "bastion"], ["scrap_warden", "rivet_brute", "needle_drone"], 23)
	_drive(cm, 40)
	t.assert_true(cm.is_game_over(), "four pilots fight it out (%s)" % ("won" if cm.result == CombatManager.Result.WIN else "lost"))
	t.assert_true(cm.pilot_stats(3) != cm.pilot_stats(0), "each pilot keeps their own stats")
	t.assert_true(range(4).all(func(i): return cm.pilot_stats(i).get_stat("cards_played") > 0), "every pilot played cards")

static func _record(t: TestContext) -> void:
	t.group("co-op: fight records")
	var ws: Array[MechData] = [_mech("rivet_brute"), _mech("needle_drone")]
	var p0 := _mech("bastion")
	var p1 := _mech("jackal")
	var rec := FightRecord.begin(p0, ws, 31, [], {}, [p1])
	var cm := CombatManager.new(p0, ws, 31)
	cm.add_pilot(p1)
	cm.start_combat()
	FightRecord.set_opening(rec, p0, ws, [p1])
	_drive(cm)
	FightRecord.finish(rec, cm, FightRecord.result_name(cm.result))
	var back: Dictionary = JSON.parse_string(JSON.stringify(rec))
	t.assert_eq((back.get("partners", []) as Array).size(), 1, "the record holds the partner")
	t.assert_eq((back.get("pilot_stats", []) as Array).size(), 2, "and each pilot's stats")
	var r := FightRecord.replay(back)
	t.assert_true(r["ok"] and r["matches"], "a co-op record replays the same fight (%s in %d turns)" % [r.get("result", "?"), r.get("turns", 0)])

static func _scaling(t: TestContext) -> void:
	t.group("co-op: scaling")
	var regs := ["scrap_warden", "needle_drone", "rivet_brute"]
	var solo := CoopScaling.encounter(["rivet_brute"], 1, false, regs, 5)
	t.assert_eq(solo, {"enemies": ["rivet_brute"], "reserve": []}, "one pilot: the encounter as rolled")
	var two := CoopScaling.encounter(["rivet_brute"], 2, false, regs, 5)
	t.assert_eq((two["enemies"] as Array).size(), 2, "two pilots: one more enemy, in a free slot")
	var four := CoopScaling.encounter(["rivet_brute", "needle_drone"], 4, false, regs, 5)
	t.assert_eq((four["enemies"] as Array).size(), 3, "four pilots: the 3 slots fill")
	t.assert_eq((four["reserve"] as Array).size(), 2, "and the rest wait in reserve")
	t.assert_eq(CoopScaling.encounter(["rivet_brute", "needle_drone"], 4, false, regs, 5), four, "the same draw on every machine")
	var boss := CoopScaling.encounter(["anchor"], 3, true, regs, 5)
	t.assert_eq(boss["enemies"], ["anchor"], "a boss starts alone")
	t.assert_eq((boss["reserve"] as Array).size(), 2, "with reinforcements for each extra pilot")
	var m := _mech("anchor")
	var hp := m.max_hp()
	CoopScaling.apply_to_enemies([m], 3)
	t.assert_true(m.max_hp() > hp, "more HP with more pilots (%d -> %d)" % [hp, m.max_hp()])
	t.assert_eq(m.extra_cards, 1 * 2, "a boss plays more cards a turn")
	var one := _mech("anchor")
	CoopScaling.apply_to_enemies([one], 1)
	t.assert_eq(one.max_hp(), hp, "one pilot: unchanged")

static func _reinforcements(t: TestContext) -> void:
	t.group("co-op: reinforcements")
	var ws: Array[MechData] = [_mech("needle_drone")]
	var cm := CombatManager.new(_mech("bastion"), ws, 41)
	cm.add_pilot(_mech("redline"))
	var waiting := _mech("scrap_warden")
	cm.reserve = [waiting] as Array[MechData]
	var arrived := []
	cm.reinforcement_arrived.connect(func(mm, slot): arrived.append([mm, slot]))
	cm.start_combat()
	t.assert_eq(cm.enemies.size(), 1, "the reserve waits off screen")
	cm.apply({"type": "end_turn", "pilot": 0})
	cm.apply({"type": "end_turn", "pilot": 1})
	t.assert_eq(cm.enemies.size(), 2, "round 2: it walks into an empty slot")
	t.assert_true(arrived.size() == 1 and arrived[0][0] == waiting and arrived[0][1] == 1, "the arrival is announced with its slot")
	t.assert_true(cm.enemy_plans.has(waiting), "it plans like the others")
	# a full field: a reinforcement waits for a slot to fall
	var ws2: Array[MechData] = [_mech("needle_drone"), _mech("needle_drone"), _mech("needle_drone")]
	var cm2 := CombatManager.new(_mech("bastion"), ws2, 43)
	cm2.add_pilot(_mech("jackal"))
	var w2 := _mech("rivet_brute")
	cm2.reserve = [w2] as Array[MechData]
	cm2.start_combat()
	for w in ws2:
		_down(w)
	cm2.apply({"type": "end_turn", "pilot": 0})
	cm2.apply({"type": "end_turn", "pilot": 1})
	t.assert_eq(cm2.result, CombatManager.Result.NONE, "the field falls but the reserve waits: not won yet")
	t.assert_true(cm2.enemies.has(w2), "the reinforcement walked into a fallen slot")
	t.assert_true(cm2.enemy_plans.has(w2), "and shows its plan")
	_down(w2)
	cm2.apply({"type": "end_turn", "pilot": 0})
	cm2.apply({"type": "end_turn", "pilot": 1})
	t.assert_eq(cm2.result, CombatManager.Result.WIN, "the reserve empty and the field down: won")
	t.assert_eq(cm2.pilot_stats(0).get_stat("enemies_destroyed"), 4, "every fallen enemy counts")
	# a record with a reserve replays
	var ws3: Array[MechData] = [_mech("rivet_brute")]
	var p0 := _mech("bastion")
	var p1 := _mech("bastion")
	var res: Array[MechData] = [_mech("needle_drone"), _mech("scrap_warden")]
	var rec := FightRecord.begin(p0, ws3, 47, [], {}, [p1], res)
	var cm3 := CombatManager.new(p0, ws3, 47)
	cm3.add_pilot(p1)
	cm3.reserve = res
	cm3.start_combat()
	FightRecord.set_opening(rec, p0, ws3, [p1])
	_drive(cm3)
	FightRecord.finish(rec, cm3, FightRecord.result_name(cm3.result))
	var r := FightRecord.replay(JSON.parse_string(JSON.stringify(rec)))
	t.assert_true(r["ok"] and r["matches"], "a fight with reinforcements replays the same (%s, %d turns)" % [r.get("result", "?"), r.get("turns", 0)])
