class_name GroupVote
extends RefCounted
## A co-op group choice (Logan, 2026-12-11): where the team goes next, which
## event choice it takes. If every pilot picked the same, that's it; if not,
## a roll between the options picked (each picked option once, however many
## pilots picked it), shown as a back-and-forth like a gamble's. The roll is
## the run's team RNG, so every machine lands on the same option.

## `picks`: seat -> option (an int or String). Returns {"choice", "options",
## "rolled"}: the options the roll was between (in pick order, sorted for a
## stable order), and whether there was a roll at all.
static func resolve(picks: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var options := []
	var seats := picks.keys()
	seats.sort()
	for s in seats:
		if not options.has(picks[s]):
			options.append(picks[s])
	if options.is_empty():
		return {"choice": null, "options": [], "rolled": false}
	if options.size() == 1:
		return {"choice": options[0], "options": options, "rolled": false}
	return {"choice": options[rng.randi() % options.size()], "options": options, "rolled": true}
