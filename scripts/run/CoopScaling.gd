class_name CoopScaling
extends RefCounted
## How a fight grows with its pilots (balance.json "coop"; Frontlines Co-op,
## Phase 21.3): extra regulars from the location, the overflow past the 3
## enemy slots waiting in reserve (CombatManager.reserve), more HP for every
## enemy, and a boss's extra cards and reinforcements. One pilot changes
## nothing.

static func num(key: String, fallback: float) -> float:
	return Balance.get_num("coop", key, fallback)

## The fight's enemy ids for `pilots` pilots: {"enemies": the ones in the
## slots, "reserve": the ones waiting}. `ids` is the solo encounter, `boss`
## whether it's a boss fight, `regulars` the location's regulars to draw the
## extras from, `seed_value` makes the draw the same on every machine.
static func encounter(ids: Array, pilots: int, boss: bool, regulars: Array, seed_value: int) -> Dictionary:
	var out := ids.duplicate()
	var extra := 0
	if pilots > 1 and not regulars.is_empty():
		var per := num("boss_reinforcements_per_pilot", 1) if boss else num("extra_enemies_per_pilot", 1)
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

## Raises every enemy's HP (and a boss's card cap) for `pilots` pilots.
static func apply_to_enemies(enemies: Array, pilots: int) -> void:
	if pilots <= 1:
		return
	var mult := 1.0 + num("hp_per_pilot", 0.15) * (pilots - 1)
	for m in enemies:
		for c in (m as MechData).components:
			c.max_hp = maxi(1, roundi(c.max_hp * mult))
			c.current_hp = maxi(1, roundi(c.current_hp * mult))
		if (m as MechData).tier == "boss":
			(m as MechData).extra_cards = int(round(num("boss_cards_per_pilot", 1) * (pilots - 1)))
