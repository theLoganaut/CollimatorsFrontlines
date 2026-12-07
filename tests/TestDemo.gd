class_name TestDemo
extends RefCounted
## The demo build (Demo, data/demo.json): hidden locations stay out of the
## daily run and the directives, and a run notes the parts it shows the pilot
## (RunData.parts_seen, saved with the run) for the Hangar's locks.

static func _mission() -> Dictionary:
	var missions: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/missions.json"))["missions"]
	var m: Dictionary = missions["assault"].duplicate(true)
	m["id"] = "assault"
	return m

static func run_all(t: TestContext) -> void:
	t.group("Demo: hidden locations")
	var all: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/sectors.json"))["locations"]
	var ids: Array = all.map(func(l): return l["id"])
	t.assert_true(Demo.hidden_locations().all(func(id): return ids.has(id)), "every hidden location is in sectors.json")
	t.assert_eq(Demo.visible_locations(all).size(), all.size() - Demo.hidden_locations().size(), "visible_locations leaves the hidden ones out")
	var daily_ok := true
	for day in range(1, 29):
		daily_ok = daily_ok and not Demo.location_hidden(Daily.setup("2027-02-%02d" % day)["location_id"])
	t.assert_true(daily_ok, "a month of daily runs never lands on a hidden location")

	t.group("Demo: a run notes the parts it shows")
	var run := RunData.new(all[0], DataLoader.load_mech_from_file("res://tests/fixtures/bastion_classic.json"), 7, _mission())
	t.assert_true(run.parts_seen.is_empty(), "a new run has seen nothing yet")
	run.reward = {"scraps": 0, "scraps_taken": false, "options": {"hardpoint": ["hp_a", "hp_b"], "reactor": ["re_a"]}, "category": "", "part_taken": false}
	run.choose_reward_category("hardpoint")
	t.assert_eq(run.parts_seen, ["hp_a", "hp_b"], "opening a salvage crate shows its parts (only that crate's)")
	var some_id: String = ComponentLibrary.all_ids()[0]
	run.new_part(some_id)
	t.assert_true(run.parts_seen.has(some_id), "a part gained is seen")
	run.see_parts([some_id])
	t.assert_eq(run.parts_seen.count(some_id), 1, "noted once")
	RunShop.stock_shop(run)
	var stock: Array = run.shop["parts"].filter(func(id): return id != RunData.NO_STOCK)
	t.assert_true(not stock.is_empty() and stock.all(func(id): return run.parts_seen.has(id)), "an autonomous bay's stock is seen without buying")
	var back := RunSave.from_dict(RunSave.to_dict(run), all[0], _mission())
	t.assert_eq(back.parts_seen, run.parts_seen, "saved and loaded with the run")
