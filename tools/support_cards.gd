extends SceneTree
## Lists every card that can be played on a co-op partner (CardData.can_support):
## part, card, Heat, and what it gives. Usage: Godot --headless -s tools/support_cards.gd

func _initialize() -> void:
	var n := 0
	for id in ComponentLibrary.all_ids():
		var comp := ComponentLibrary.make(id)
		for c in comp.cards:
			if c.can_support():
				n += 1
				var gives := []
				for s in c.statuses:
					gives.append("%s %d (%s)%s" % [s.status, s.stacks, s.target, "" if CardData.is_support_status(s) else " stays home"])
				for k in c.rule:
					gives.append("%s %s" % [k, c.rule[k]])
				print("%s | %s | %s | %d heat | %s" % [comp.name, ComponentLibrary.definition(id).get("rarity", ""), c.name, c.heat_cost, ", ".join(gives)])
	print("%d support cards" % n)
	quit()
