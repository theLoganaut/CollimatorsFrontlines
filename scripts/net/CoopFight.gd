class_name CoopFight
extends RefCounted
## A co-op run's fight, built the same way on every machine (Frontlines
## Co-op, Phase 21.5): the same pilots in seat order, the same enemies and
## reserve from the run, the same seed (from the run, so nothing has to be
## sent), the fight-start effects after start_combat as CombatScene does.

## The fight's seed: the same on every machine.
static func seed_for(run: RunData) -> int:
	return absi(hash([run.seed_value, run.current_node_id, run.path.size(), "fight"])) % 1000000000

## `auto`: enemy turns resolve at once (no screen steps them). `lines`
## gets the fight-start lines for the combat log.
static func build(run: RunData, home: int = 0, auto: bool = true, lines: Array[String] = []) -> CombatManager:
	run.prepare_player_for_fight()
	var team := run.pilot_mechs()
	var enemies := run.encounter_enemies()
	var cm := CombatManager.new(team[0], enemies, seed_for(run))
	cm.auto_resolve_enemy_turn = auto
	for k in range(1, team.size()):
		cm.add_pilot(team[k])
	cm.reserve = run.fight_reserve
	cm.start_combat()
	lines.clear()
	lines.append_array(run.apply_fight_start_effects(team[0], enemies))
	cm.set_home(home)
	return cm

## The fight is over: the run takes the result (salvage, revival, or the end).
static func finish(run: RunData, cm: CombatManager) -> void:
	var per := []
	for k in range(cm.pilot_count()):
		per.append(cm.pilot_stats(k))
	if cm.result == CombatManager.Result.WIN:
		run.fight_won(per[0], per)
	else:
		run.fight_lost(per[0], per)

## A short fingerprint of the fight's state (CoopSync compares them).
static func fingerprint(cm: CombatManager) -> String:
	var parts: Array[String] = ["t%d p%d r%s c%d q%d" % [cm.turn_number, cm.phase, str(cm.rng.state), cm.command_log.size(), cm.reserve.size()]]
	var mechs: Array = []
	mechs.append_array(cm.players())
	mechs.append_array(cm.enemies)
	for m in mechs:
		var md := m as MechData
		var line := "%s h%d b%d %s" % [md.id, md.current_heat, md.banked_heat, _statuses(md.mech_statuses)]
		for c in md.components:
			line += " %s:%d%s%s" % [c.id, c.current_hp, "x" if c.destroyed else "", _statuses(c.statuses)]
		parts.append(line)
	return "\n".join(parts)

static func _statuses(list: Array[StatusInstance]) -> String:
	return ",".join(list.map(func(s): return "%s%d" % [s.status, s.stacks]))
