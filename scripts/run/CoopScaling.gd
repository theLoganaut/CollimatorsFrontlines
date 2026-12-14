class_name CoopScaling
extends RefCounted
## How a fight grows with its pilots (balance.json "coop"; Frontlines Co-op,
## Phase 21.3): extra regulars from the location, the overflow past the 3
## enemy slots waiting in reserve (CombatManager.reserve), more HP for every
## enemy, and a boss's extra cards and reinforcements. One pilot changes
## nothing.

static func num(key: String, fallback: float) -> float:
	return Balance.get_num("coop", key, fallback)

## A per-tier value: "<tier>_<key>" if balance.json has one (elite_hp_per_pilot,
## boss_hp_per_pilot, elite_extra_enemies_per_pilot), else "<key>".
## The per-tier keys in balance.json today, named here so validate_data sees them read.
const TIER_KEYS := ["elite_hp_per_pilot", "boss_hp_per_pilot", "elite_damage_per_pilot", "boss_damage_per_pilot"]
static func tier_num(tier: String, key: String, fallback: float) -> float:
	return num("%s_%s" % [tier, key], num(key, fallback))

## The fight's enemy ids for `pilots` pilots: {"enemies": the ones in the
## slots, "reserve": the ones waiting}. `ids` is the solo encounter, `boss`
## whether it's a boss fight, `regulars` the location's regulars to draw the
## extras from, `seed_value` makes the draw the same on every machine.
static func encounter(ids: Array, pilots: int, boss: bool, regulars: Array, seed_value: int, elite: bool = false) -> Dictionary:
	var out := ids.duplicate()
	var extra := 0
	if pilots > 1 and not regulars.is_empty():
		var per := num("boss_reinforcements_per_pilot", 1) if boss else tier_num("elite" if elite else "regular", "extra_enemies_per_pilot", 1)
		extra = int(round(per * (pilots - 1)))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_value, "coop", ids])
	var added := []
	for i in range(extra):
		added.append(regulars[rng.randi() % regulars.size()])
	var slots := int(num("slots", 3))
	if boss: # the boss fights alone at first; its reinforcements come as slots open
		return {"enemies": out, "reserve": added}
	out.append_array(added)
	return {"enemies": out.slice(0, slots), "reserve": out.slice(slots)}

## Multiplies `m`'s card damage by `mult` (rounded, at least 1) and notes it
## on the mech (FightRecord.mech_from_dict calls it again on rebuilt parts).
static func scale_damage(m: MechData, mult: float) -> void:
	m.damage_mult = mult
	if is_equal_approx(mult, 1.0):
		return
	for c in m.components:
		for card in c.cards:
			if card.damage_max > 0:
				card.damage_min = maxi(1, roundi(card.damage_min * mult))
				card.damage_max = maxi(card.damage_min, roundi(card.damage_max * mult))

## Raises every enemy's HP (and a boss's card cap) for `pilots` pilots.
static func apply_to_enemies(enemies: Array, pilots: int) -> void:
	if pilots <= 1:
		return
	for m in enemies:
		var mult := 1.0 + tier_num((m as MechData).tier, "hp_per_pilot", 0.15) * (pilots - 1)
		for c in (m as MechData).components:
			c.max_hp = maxi(1, roundi(c.max_hp * mult))
			c.current_hp = maxi(1, roundi(c.current_hp * mult))
		# their cards' damage, times 1 + <tier>_damage_per_pilot per extra pilot (default 0: off)
		scale_damage(m, 1.0 + tier_num((m as MechData).tier, "damage_per_pilot", 0.0) * (pilots - 1))
		if (m as MechData).tier == "boss":
			(m as MechData).extra_cards = int(round(num("boss_cards_per_pilot", 1) * (pilots - 1)))
