extends Node
## Dev tool: opens one run screen in a set-up state and saves a PNG, to
## check layouts without playing to them. Needs a window (not --headless):
##   Godot --path . res://tools/Screenshot.tscn -- <shop|combat|combat_play|map|refit|event>[_settings] <out.png> [seconds] [event id] [choice taken]
##        [--colorblind] [--reduce-motion] [--tutorial=<step> (the training coach at that step of Tutorial.STEPS)]
##        [--feedback-dry (also writes what Send feedback would post: <out>.txt and <out>.zip)] [--pad-page (with _settings: the gamepad controls page)]
##        [--enemies=needle_drone,scrap_warden (combat: fight these)]
##        [--mech=redline (the player's mech, default bastion)]
##        [--location=mining_grounds (the run's location, default shipyard)] [--background=<id> (combat: use this one)]
##        [--threat=4 (the run's threat level; 4 opens a boss fight on its phase-2 transformation)]
##        [--store (Steam page shots: no Feedback buttons or build label; tools/steam_screenshots.sh takes the set)]
##        [--category=reactor (reward_parts / reward_mech: the category picked; default hardpoint)]
## combat_coop: a co-op fight, this machine hosting with nobody connected: [--pilots=2..4] [--view=<seat> (a partner's
## mech on show)] [--support (the support part picker on pilot 2) | --support-list (just the pilot list)] [--paused]
## [--play (an attack sent through the session, then End Turn; prints what came back)]
## reward_surprise <out folder>: presses Surprise me and saves frames of the rolls.
## orders_take <out folder> <seconds> <order id> [surprise | <category>]: takes that order on the orders panel (then
## Surprise me or that crate for a pick) and saves frames: the gambles' reveals, the crate picks.
##        [--stay (a run screen: open it set up and leave the game running to play, no PNG; e.g. reward x --stay)]
## A screen name ending in _settings opens the settings menu over it.
## "hub_<station>" [tab] opens a War Room station (hub_pilot_log mechs).
## "weather" <out folder> <frames> <background id> [interval] saves a frame every 0.25 s (or interval) of
## that background and its weather (rain, snow, dust), to watch it move.
## "whats_new" opens the War Room with the What's New?! board up.
## "warroom_left" / "warroom_right" [station id | arrow_left | arrow_right] turn the War Room to a side wall (hovering that);
## "warroom_pan" catches the pan to the right wall halfway.
## coop_run <out folder> <map|event|reward|refit|repair|shop|debrief> [--split] [--partner-refit (map: Vex at their own opening refit)]: a 2-pilot run (this machine hosts
## Ash; Vex's moves are put in for them) played through one stop, saving numbered frames: the stop, this pilot's
## vote or Ready, the roll between split votes (--split: Vex picks another stop/choice), and the screen after.
## "coop_lobby" / "coop_guest" / "coop_start": the War Room's co-op lobby (hosting with two made-up guests, as a guest, before hosting).
## "threat" <out> [seconds] [level] opens the War Table with the Shipyard's pop-up at
## that threat level (the levels below it cleared; the profile isn't saved).
## "daily" opens the War Room, zooms into the War Table and opens the Daily
## Operation's pop-up (it reads the real profile but never saves it).
## combat_keys does the same with key presses (number keys, Tab, Enter, E).
## combat_reveal just waits (the opening passive reveal, with no card played).
## combat_preview primes a protocol, then hovers an attack card that would overheat (the red edge
## glow, the backlash on the player's health bar) while aiming it at the
## weakest enemy part (the damage on its health bar, the part it destroys).
## combat_disrupt aims a sure kill at the enemy part with the most shown steps and
## Disables/Shocks another's for real (the disrupt preview's marks, the struck-out and
## down-arrow ones), with the first intent hovered (its glossary).
## combat_play drives three turns through the combat screen's own handlers
## (card drops on enemy parts, End Turn) and prints the command log: a smoke
## test of the UI path.
## combat_record plays a whole fight that way (up to 15 turns, at 3× speed),
## writes its recording (FightRecord) to <out.png>.json, and checks that it
## replays headless to the same end: the UI path and the rules agree.
## refit_drag picks a part up with a click, turns it with the rotate key,
## puts it down with a second click, then drags one into Cargo holding the
## button; prints what happened at each step.
## combat_pad fakes a gamepad (Input.parse_input_event): RB picks a card,
## A fires it, the stick moves the cursor; prints what happened.
## replay <out.png> [seconds] <record.json> opens a recorded fight in the
## combat screen's replay mode and prints whether it ended as recorded.
## profile_<screen> (profile_combat, profile_map) measures instead of saving:
## vsync off, then frame time and draw calls over 6 seconds,
## once as is and once with each experiment (no MSAA on HoloTerrain, no weather).
## It never saves the run or touches the profile.

## --store: every frame, hide what a player on the Steam page shouldn't see
## (the Feedback buttons, the "v0.2.2 · Dev build" label).
func _hide_dev_bits() -> void:
	# in a fight, keep the real mouse off the hand (it would lift whatever card it's over), over the enemies
	var cs := get_tree().current_scene
	var vr := get_viewport().get_visible_rect().size
	if cs != null and "combat" in cs and get_viewport().get_mouse_position().distance_to(Vector2(vr.x * 0.5, vr.y * 0.32)) > 2.0:
		get_viewport().warp_mouse(Vector2(vr.x * 0.5, vr.y * 0.32))
	for n in get_tree().root.find_children("*", "Button", true, false):
		if n.text == "Feedback":
			n.modulate.a = 0.0
	for n in get_tree().root.find_children("*", "Label", true, false):
		if n.text == BuildInfo.label():
			n.visible = false

func _ready() -> void:
	FocusPause.enabled = false # the window is seldom in front while a shot is taken
	var args := OS.get_cmdline_user_args()
	# display settings for this shot only (never saved): --colorblind --reduce-motion
	for a in args.duplicate():
		if a.begins_with("--"):
			args.erase(a)
			if a == "--colorblind":
				GameSettings.colorblind = true
			elif a == "--reduce-motion":
				GameSettings.reduce_motion = true
			elif a.begins_with("--tutorial="): # the training coach at this step (never saved)
				Tutorial.start()
				Tutorial.step = int(a.get_slice("=", 1))
			elif a == "--seen-all": # the codex as if every enemy and order had been met (not saved)
				for f in DirAccess.get_files_at("res://data/mechs"):
					Profile.seen_enemies.append(f.get_basename())
				for o in DeploymentOrders.all():
					Profile.seen_orders.append(o["id"])
	# no one-time Operator tips in shots (they'd save to the real profile), unless asked for
	GameSettings.operator_tips = "--explain" in OS.get_cmdline_user_args()
	# --store: shots for the Steam page, without the Feedback buttons and the build label
	if "--store" in OS.get_cmdline_user_args():
		get_tree().process_frame.connect(_hide_dev_bits)
	GameSettings.apply()
	var what: String = args[0] if args.size() > 0 else "shop"
	var settings := what.ends_with("_settings") # open the settings menu over the screen
	if settings:
		what = what.trim_suffix("_settings")
	var profiling := what.begins_with("profile_")
	if profiling:
		what = what.trim_prefix("profile_")
	var out: String = args[1] if args.size() > 1 else "/tmp/shot.png"
	var wait: float = float(args[2]) if args.size() > 2 else 2.5
	if what == "weather": # weather <out folder> <frames> <background id> [interval s]: one background and its weather
		var field := PlayField.new()
		get_tree().root.add_child.call_deferred(field)
		await get_tree().process_frame
		field.size = Vector2(get_viewport().get_visible_rect().size)
		for b in GameData.backgrounds():
			if b["id"] == (args[3] if args.size() > 3 else ""):
				field.set_background(b)
		for i in range(int(wait)):
			await get_tree().create_timer(float(args[4]) if args.size() > 4 else 0.25).timeout
			get_viewport().get_texture().get_image().save_png("%s/%03d.png" % [out, i])
		print("saved ", int(wait), " frames to ", out)
		get_tree().quit()
		return
	if what.begins_with("hub_"): # a War Room station: hub_pilot_log [tab], hub_info_bay [tab], hub_directives...
		var station: Node = load(SceneRouter.get(what.trim_prefix("hub_").to_upper())).instantiate()
		get_tree().root.add_child.call_deferred(station)
		get_tree().set_deferred("current_scene", station)
		await get_tree().create_timer(1.0).timeout
		if args.size() > 3 and "_tab" in station:
			station._tab = args[3]
			station._rebuild() if station.has_method("_rebuild") else station._fill()
		elif args.size() > 3 and station.has_method("_show_detail_id"): # hub_hangar <out> <s> <part id>: inspect it, armory scrolled to the end (the locked parts)
			station._show_detail_id(args[3])
			await get_tree().process_frame
			station._armory._scroll.scroll_vertical = 100000
		if "--open-stats" in OS.get_cmdline_user_args(): # the Pilot Log: open the first run's Stats
			await get_tree().process_frame
			for b in station.find_children("*", "Button", true, false):
				if b.text == "Stats":
					b.button_pressed = true
					break
		await get_tree().create_timer(wait).timeout
		get_viewport().get_texture().get_image().save_png(out)
		print("saved ", out)
		get_tree().quit()
		return
	if what in ["warroom_left", "warroom_right", "warroom_pan"]: # a side wall (warroom_pan: caught mid-pan to the right wall, [hover station id])
		var wv: Node = load(SceneRouter.WAR_ROOM).instantiate()
		get_tree().root.add_child.call_deferred(wv)
		get_tree().set_deferred("current_scene", wv)
		await get_tree().create_timer(1.5).timeout
		if not Tutorial.active:
			Tutorial._root.visible = false
		wv._operator.visible = false
		if what == "warroom_pan":
			wv._pan_to(1)
			await get_tree().create_timer(0.12).timeout
		else:
			wv._pan_to(-1 if what == "warroom_left" else 1, true)
			if args.size() > 3: # hover a station
				await get_tree().process_frame
				var spot: Control = wv._arrows[-1 if args[3] == "arrow_left" else 1] if args[3].begins_with("arrow") else wv._stations[args[3]]
				var at: Vector2 = spot.get_global_rect().get_center()
				await _mouse_move(at)
				await _mouse_move(at + Vector2(1, 0))
			await get_tree().create_timer(wait).timeout
		get_viewport().get_texture().get_image().save_png(out)
		print("saved ", out)
		get_tree().quit()
		return
	if what in ["coop_lobby", "coop_guest", "coop_start"]: # the War Room's co-op lobby: hosting with 2 made-up guests (coop_guest: as a guest sees it; coop_start: before hosting)
		var wl: Node = load(SceneRouter.WAR_ROOM).instantiate()
		get_tree().root.add_child.call_deferred(wl)
		get_tree().set_deferred("current_scene", wl)
		await get_tree().create_timer(1.5).timeout
		Tutorial._root.visible = false
		Profile.saving_off = true
		if what != "coop_start":
			CoopSession.host_local()
			await get_tree().create_timer(0.3).timeout
			CoopSession.lobby.append({"key": "vex", "id": 2, "name": "Vex", "mech": "redline", "loadout": [], "ready": true})
			CoopSession.lobby.append({"key": "kaito", "id": 3, "name": "Kaito", "mech": "jackal", "loadout": [], "ready": false})
			CoopSession.plan = {"location": "Shipyard", "mission": "Assault"}
			if what == "coop_guest": # seen from Vex's seat
				CoopSession.transport.my_id = 2
				CoopSession.transport.host_id = 1
				CoopSession.my_key = "vex"
			CoopSession.lobby_changed.emit()
		wl._coop_panel.visible = true
		wl._coop_panel._rebuild()
		await get_tree().process_frame
		wl._place_coop_panel()
		await get_tree().create_timer(wait).timeout
		get_viewport().get_texture().get_image().save_png(out)
		print("saved ", out)
		CoopSession.leave()
		get_tree().quit()
		return
	if what == "continue" or what == "warroom" or what == "warroom_name" or what == "whats_new": # the War Room (its Operator line); "continue" opens a saved run's box (read only); warroom_name: the Operator asking for the base's name (never saved)
		var wr: Node = load(SceneRouter.WAR_ROOM).instantiate()
		get_tree().root.add_child.call_deferred(wr)
		get_tree().set_deferred("current_scene", wr)
		await get_tree().create_timer(1.5).timeout
		if what == "warroom_name":
			Tutorial.ask_base_name()
			if args.size() > 3: # type a name and press Enter (this one does save the profile)
				await get_tree().create_timer(1.0).timeout
				Tutorial._name_edit.text = args[3]
				Tutorial._name_edit.text_submitted.emit(args[3])
		elif Tutorial.has_method("skip") and not Tutorial.active: # (--tutorial: the coach's step stays up)
			Tutorial._root.visible = false
		if what == "continue" and SaveGame.has_save():
			wr.popup.open_continue(SaveGame.summary())
		if what == "whats_new": # the What's New?! board, read or not ([tab]: "next" swaps to What's Next?! / On Release)
			WhatsNewDialog.open(get_tree())
			if args.size() > 3 and args[3] == "next":
				await get_tree().process_frame
				WhatsNewDialog._open._showing_next = true
				WhatsNewDialog._open._fill()
		await get_tree().create_timer(wait).timeout
		get_viewport().get_texture().get_image().save_png(out)
		print("saved ", out)
		get_tree().quit()
		return
	if what == "popup": # the War Table, zoomed in, with a location's pop-up open ([location id], default shipyard)
		var wr2: Node = load(SceneRouter.WAR_ROOM).instantiate()
		get_tree().root.add_child.call_deferred(wr2)
		get_tree().set_deferred("current_scene", wr2)
		await get_tree().create_timer(1.0).timeout
		Tutorial._root.visible = false
		wr2._zoom_in()
		await get_tree().create_timer(2.5).timeout
		wr2._on_location_chosen(GameData.sector(args[3] if args.size() > 3 else "shipyard"))
		await get_tree().create_timer(wait).timeout
		get_viewport().get_texture().get_image().save_png(out)
		print("saved ", out)
		get_tree().quit()
		return
	if what == "table_hover": # the War Table, zoomed in, the mouse on a location's pin ("top" / "bottom": the highest / lowest on the map)
		var wr3: Node = load(SceneRouter.WAR_ROOM).instantiate()
		get_tree().root.add_child.call_deferred(wr3)
		get_tree().set_deferred("current_scene", wr3)
		await get_tree().create_timer(1.0).timeout
		Tutorial._root.visible = false
		wr3._zoom_in()
		await get_tree().create_timer(3.0).timeout
		var view: SectorMapView = wr3.find_children("*", "SectorMapView", true, false)[0]
		var rects: Array = view.marker_rects()
		var pick := 0
		for i in range(rects.size()):
			var lower: bool = rects[i].position.y > rects[pick].position.y
			if (lower if (args.size() > 3 and args[3] == "bottom") else not lower):
				pick = i
		var at: Vector2 = view.get_global_transform() * view._symbol_pos(pick)
		await _mouse_move(at)
		await _mouse_move(at + Vector2(1, 0))
		await get_tree().create_timer(wait).timeout
		get_viewport().get_texture().get_image().save_png(out)
		print("saved ", out)
		get_tree().quit()
		return
	if what == "daily": # the War Table, zoomed in, with the Daily Operation's pop-up open
		var room: Node = load(SceneRouter.WAR_ROOM).instantiate()
		get_tree().root.add_child.call_deferred(room)
		get_tree().set_deferred("current_scene", room)
		await get_tree().create_timer(1.0).timeout
		room._zoom_in()
		await get_tree().create_timer(2.5).timeout
		room._on_daily()
		await get_tree().create_timer(wait).timeout
		get_viewport().get_texture().get_image().save_png(out)
		print("saved ", out)
		get_tree().quit()
		return
	if what == "threat": # the War Table with a location's pop-up open at a threat level: threat <out> [seconds] [level]
		Profile.saving_off = true
		var level := int(args[3]) if args.size() > 3 else 3
		var loc: Dictionary = GameData.sector("shipyard")
		Profile.threat["shipyard"] = {"cleared": maxi(level - 1, -1), "picked": level}
		var room: Node = load(SceneRouter.WAR_ROOM).instantiate()
		get_tree().root.add_child.call_deferred(room)
		get_tree().set_deferred("current_scene", room)
		await get_tree().create_timer(1.0).timeout
		room._zoom_in()
		await get_tree().create_timer(2.5).timeout
		for d in _all(get_tree().root, "WhatsNewDialog"):
			d.queue_free()
		room._on_location_chosen(loc)
		await get_tree().create_timer(wait).timeout
		get_viewport().get_texture().get_image().save_png(out)
		print("saved ", out)
		get_tree().quit()
		return
	if what == "replay": # a recorded fight, played back
		var rec = JSON.parse_string(FileAccess.get_file_as_string(args[3]))
		GameSettings.speed = 3.0
		CombatScene.replay_record = rec
		var cs_inst: Node = load(SceneRouter.COMBAT).instantiate()
		get_tree().root.add_child.call_deferred(cs_inst)
		get_tree().set_deferred("current_scene", cs_inst)
		await get_tree().create_timer(wait).timeout
		get_viewport().get_texture().get_image().save_png(out)
		print("saved ", out)
		var cm: CombatManager = cs_inst.combat
		var limit := Time.get_ticks_msec() + 240000
		while not cm.is_game_over() and Time.get_ticks_msec() < limit and cm.command_log.size() < rec["commands"].size():
			await get_tree().create_timer(0.5).timeout
		while not cm.is_game_over() and not cm.is_player_turn() and Time.get_ticks_msec() < limit:
			await get_tree().create_timer(0.5).timeout
		print("replay: %d/%d commands, turn %d (recorded %d), dealt %d (recorded %d), result %s (recorded %s)" % [
			cm.command_log.size(), rec["commands"].size(), cm.turn_number, int(rec["turns"]),
			cm.stats.get_stat("damage_dealt"), int(rec["stats"].get("damage_dealt", 0)), FightRecord.result_name(cm.result), rec["result"]])
		get_tree().quit()
		return
	if what == "coop_run":
		await _coop_run(out, args[2] if args.size() > 2 else "map")
		get_tree().quit()
		return
	var mission := GameData.mission("assault").duplicate(true)
	var location_id := "shipyard"
	var mech_id := "bastion"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mech="): # the player's mech (redline, bastion, jackal)
			mech_id = a.trim_prefix("--mech=")
		elif a.begins_with("--enemies="):
			mission["encounter"] = a.trim_prefix("--enemies=").split(",")
		elif a.begins_with("--location="):
			location_id = a.trim_prefix("--location=")
		elif a.begins_with("--threat="): # the run's threat level (4: a boss opens in phase 2)
			mission["threat"] = int(a.trim_prefix("--threat="))
		elif a.begins_with("--background="): # keep only this background, so the fight uses it
			var bg_id := a.trim_prefix("--background=")
			GameData._backgrounds = GameData.backgrounds().filter(func(b): return b.get("id", "") == bg_id)
	var run := RunData.new(GameData.sector(location_id), GameData.player_mech(mech_id), 12345, mission)
	RunState.run = run
	var scene := ""
	match what:
		"shop", "shop_leave":
			run.phase = RunData.PHASE_SHOP
			run._stock_shop()
			run.add_scraps(300)
			run.cargo.add(run.new_part("autocannon"))
			scene = RunState.PHASE_SCENES[RunData.PHASE_SHOP]
		"reward", "reward_parts", "reward_mech", "reward_open", "reward_surprise": # salvage after a won fight (reward_parts: a category picked; reward_mech: and SHOW MECH)
			run.choose_node(run.available_nodes()[0])
			run.fight_won()
			if what not in ["reward", "reward_open", "reward_surprise"]:
				var cat_arg := ""
				for ua in OS.get_cmdline_user_args():
					if ua.begins_with("--category="):
						cat_arg = ua.trim_prefix("--category=")
				run.choose_reward_category(cat_arg if cat_arg != "" else "hardpoint")
			scene = RunState.PHASE_SCENES[RunData.PHASE_REWARD]
		"debrief": # an ejected run's debrief (never recorded in the profile)
			run.eject()
			RunState.last_run = run
			RunState.run = null
			scene = RunState.DEBRIEF
		"orders_offer": # the orders panel with a real offer of three (a boost, a tradeoff, a gamble); with --stay, play it
			DeploymentOrders.offer(run)
			scene = RunState.PHASE_SCENES[RunData.PHASE_MAP]
		"orders_take": # the orders panel offering only <order id> (args[3]); it's taken and frames saved (see below)
			run.orders = {"offer": [args[3]], "chosen": "", "steps": []}
			scene = RunState.PHASE_SCENES[RunData.PHASE_MAP]
		"orders_done", "orders_go": # the deployment orders signed off on the location map (orders_go: and To the map pressed)
			DeploymentOrders.offer(run)
			for o in DeploymentOrders.all():
				var trial := RunData.new(GameData.sector(location_id), GameData.player_mech("bastion"), 12345, mission)
				trial.orders = {"offer": [o["id"]], "chosen": ""}
				DeploymentOrders.choose(trial, o["id"])
				if not trial.orders_pending() and trial.phase == RunData.PHASE_MAP:
					run.orders["offer"] = [o["id"]]
					DeploymentOrders.choose(run, o["id"])
					break
			scene = RunState.PHASE_SCENES[RunData.PHASE_MAP]
		"refit", "refit_drag":
			run.phase = RunData.PHASE_REFIT
			run.cargo.add(run.new_part("autocannon"))
			scene = RunState.PHASE_SCENES[RunData.PHASE_REFIT]
		"event", "event_map":
			run.current_node_id = run.available_nodes()[0]
			run.phase = RunData.PHASE_EVENT
			run.event = {"id": args[3] if args.size() > 3 else "live_relay", "step": "", "resolved": false, "result": ""}
			if args.size() > 4: # a choice already taken (a multi-step event's next step)
				run.resolve_event(int(args[4]))
			scene = RunState.PHASE_SCENES[RunData.PHASE_EVENT]
		"combat", "combat_reveal", "combat_end", "combat_preview", "combat_disrupt", "combat_play", "combat_keys", "combat_record", "combat_pad", "combat_status", "combat_map", "combat_retreat", "combat_feedback", "combat_hover", "combat_enemy_cards", "combat_fx":
			run.choose_node(run.available_nodes()[0])
			scene = RunState.PHASE_SCENES[RunData.PHASE_FIGHT]
		"combat_coop": # a co-op fight (--pilots=2..4), this machine the host with no one connected
			var pilots := 2
			for ua in OS.get_cmdline_user_args():
				if ua.begins_with("--pilots="):
					pilots = clampi(int(ua.trim_prefix("--pilots=")), 2, 4)
			var names := ["Ash", "Vex", "Kaito", "Ruth"]
			run.pilots[0].name = names[0]
			for k in range(1, pilots):
				run.add_pilot(GameData.player_mech(["redline", "jackal", "bastion"][k - 1]), 0, names[k])
			run.choose_node(run.available_nodes()[0])
			var t := LocalTransport.new(24990)
			t.host(4)
			var sync := CoopSync.new(t, "k0")
			sync.ui = true
			sync.report_dir = ""
			sync.host_start(run, range(pilots).map(func(i): return "k%d" % i))
			CoopSession.transport = t
			CoopSession.sync = sync
			scene = RunState.PHASE_SCENES[RunData.PHASE_FIGHT]
		_:
			scene = RunState.PHASE_SCENES[RunData.PHASE_MAP]
	# Added beside this node (a scene change would free it mid-wait).
	var inst: Node = load(scene).instantiate()
	get_tree().root.add_child.call_deferred(inst)
	get_tree().set_deferred("current_scene", inst)
	if "--stay" in OS.get_cmdline_user_args(): # play from here: the screen is set up, nothing is saved, the tool steps aside
		SaveGame.disabled = true # a made-up run: never over the real save or profile
		Profile.saving_off = true
		return
	await get_tree().create_timer(wait).timeout
	if settings:
		for n in _all_menus(get_tree().root):
			n.open()
			if "--pad-page" in OS.get_cmdline_user_args(): # Keys and controls → Gamepad
				n._show_controls(true)
				for btn in n.find_children("*", "Button", true, false):
					if btn.text == "Gamepad":
						btn.pressed.emit()
		await get_tree().create_timer(0.3).timeout
	if profiling:
		await _profile()
		get_tree().quit()
		return
	if what == "map" and args.size() > 3: # hover a stop (its path preview)
		get_tree().current_scene._on_node_hover(int(args[3]), true)
		await get_tree().create_timer(0.6).timeout
	if what == "shop_leave": # the leave button's first press (its warning)
		get_tree().current_scene._on_leave()
		await get_tree().create_timer(0.5).timeout
	if what == "combat":
		_play_one_card()
		await get_tree().create_timer(2.5).timeout
	if what == "combat_coop" and "--ping" in OS.get_cmdline_user_args(): # Vex pings an enemy part; you play a card (log colors)
		var cs = get_tree().current_scene
		if not GameSettings.log_open:
			cs._toggle_log()
		cs._on_coop_pinged(1, {"kind": "part", "enemy": 0, "part": 1})
		cs.combat_log.log_line("Vex played Spike Setup.", CombatLog.CAT_YOU, Palette.pilot_color(1))
		cs.combat_log.log_line("Bastion played Maul (2 left).", CombatLog.CAT_YOU, Palette.pilot_color(0))
		cs.combat_log.log_line("Vex is done for the turn.", CombatLog.CAT_TURN, Palette.pilot_color(1))
		await get_tree().create_timer(0.8).timeout
	if what == "combat_coop": # --view=<seat>: a partner's mech; --support: the partner list and part picker; --paused: a pilot dropped
		var cs = get_tree().current_scene
		for ua in OS.get_cmdline_user_args():
			if ua.begins_with("--view="):
				cs._show_pilot(int(ua.trim_prefix("--view=")))
			elif ua == "--paused":
				cs._on_coop_paused(1)
			elif ua == "--play": # an attack through the session, then End Turn (printed: what came back)
				var cm: CombatManager = cs.combat
				for card in cm.hand_cards():
					if card.is_attack() and cm.can_play(card):
						var e: MechData = cm.living_enemies()[0]
						print("coop play: ", cs._send(cm.play_command(card, e, e.non_destroyed_components()[0])))
						break
				await get_tree().create_timer(3.0).timeout
				print("coop after play: n=%d spent=%d locked=%s" % [cs._coop.n, cm.spent.size(), UIState.input_locked])
				cs._on_end_turn_pressed()
				await get_tree().create_timer(2.0).timeout
				print("coop after end: n=%d done=%s label=%s" % [cs._coop.n, cm.pilot_done(0), cs.turn_plate._turn.text])
			elif ua == "--support" or ua == "--support-list":
				for card in cs.combat.hand_cards():
					if card.can_support() and cs._open_support(card):
						await get_tree().create_timer(0.3).timeout
						if ua == "--support":
							cs._support._open_mech(card, 1, cs._coop.pilot_name(1), cs.combat.players()[1])
						break
		await get_tree().create_timer(0.8).timeout
	if what == "combat_fx": # every attack animation (or args[3], comma-separated), the player's then an enemy's: frames to <out>/<style>_<who>_NN.png
		await _attack_fx_reel(out, args[3].split(",") if args.size() > 3 else [])
		get_tree().quit()
		return
	if what == "orders_take": # <out folder> <order id> [surprise | <category>]: take it, then pick (Surprise me, or that crate); a frame every 0.15 s
		var panel: OrdersPanel = get_tree().current_scene.find_children("*", "OrdersPanel", true, false)[0]
		await get_tree().create_timer(0.8).timeout
		panel._take(args[3])
		var how: String = args[4] if args.size() > 4 else ""
		DirAccess.make_dir_recursive_absolute(out)
		for i in range(80):
			if i == 6 and how != "":
				if how == "surprise":
					panel._surprise_pick()
				else:
					panel._pick_crate(how)
			get_viewport().get_texture().get_image().save_png(out.path_join("f_%02d.png" % i))
			await get_tree().create_timer(0.15).timeout
		print("saved ", out)
		get_tree().quit()
		return
	if what == "orders_go": # press To the map: the panel drops away and the stops pop up
		var panel: OrdersPanel = get_tree().current_scene.find_children("*", "OrdersPanel", true, false)[0]
		panel.done.emit()
		await get_tree().create_timer(0.3).timeout
	if what == "combat_map" or what == "event_map": # the location map over the fight / the stop
		LocationMapScreen.peek(get_tree().current_scene)
		await get_tree().create_timer(2.0).timeout
	if what == "reward_open": # pick a crate ([category], default hardpoint) and save a frame every 0.15 s of the opening into <out> (a folder)
		var rs := get_tree().current_scene
		await get_tree().create_timer(0.8).timeout
		rs._choose_category(args[3] if args.size() > 3 else "hardpoint")
		DirAccess.make_dir_recursive_absolute(out)
		for i in range(36):
			get_viewport().get_texture().get_image().save_png(out.path_join("f_%02d.png" % i))
			await get_tree().create_timer(0.15).timeout
		print("saved ", out)
		get_tree().quit()
		return
	if what == "reward_surprise": # press Surprise me and save a frame every 0.15 s of the rolls and the opening into <out> (a folder)
		var rs := get_tree().current_scene
		await get_tree().create_timer(0.8).timeout
		rs._on_surprise()
		DirAccess.make_dir_recursive_absolute(out)
		for i in range(70):
			get_viewport().get_texture().get_image().save_png(out.path_join("f_%02d.png" % i))
			await get_tree().create_timer(0.15).timeout
		print("saved ", out)
		get_tree().quit()
		return
	if what == "reward_mech":
		get_tree().current_scene._show_mech()
		await get_tree().create_timer(0.5).timeout
	if what == "combat_status": # statuses on every enemy (a part's Shock, the mech's Deflect)
		var cs := get_tree().current_scene
		for e in cs.combat.enemies:
			CardResolver.add_status_to(e, e.non_destroyed_components()[0], "shock", 2, true)
			CardResolver.add_status_to(e, e.non_destroyed_components()[-1], "acid", 1, true)
			e.add_mech_status("deflect", 3)
		if "--all-statuses" in OS.get_cmdline_user_args(): # every status glyph, one per part of yours, and the grid hovered
			var sts: Array = ["shock", "acid", "burn", "deflect", "disabled", "freeze", "coolant", "jam", "offline", "absorb"]
			var parts: Array = cs.combat.player_mech.non_destroyed_components()
			for i in range(parts.size()):
				CardResolver.add_status_to(cs.combat.player_mech, parts[i], sts[i % sts.size()], 1 + i % 3, true)
				if i + 1 < parts.size() and i % 2 == 0:
					CardResolver.add_status_to(cs.combat.player_mech, parts[i], sts[(i + 5) % sts.size()], 1, true)
			# and the first enemy too, past its row's room (the "…")
			var foe: MechData = cs.combat.enemies[0]
			for i in range(sts.size()):
				CardResolver.add_status_to(foe, foe.non_destroyed_components()[i % foe.non_destroyed_components().size()], sts[i], 1 + i % 3, true)
			cs._refresh_all_panels()
			await _mouse_move(cs.player_panel.grid.get_global_rect().get_center())
			var row: PassiveRow = cs.player_panel.passive_row
			if not row._more_badge.visible:
				row = cs._panel_for(foe).passive_row
			var more: Control = row._more_badge
			if "--more" in OS.get_cmdline_user_args() and more.visible: # hover a "…" (the player's, else the enemy's: the overflow opens)
				await _mouse_move(more.get_global_rect().get_center())
				if "--pin" in OS.get_cmdline_user_args(): # right-click it, then hover a badge in the overflow
					await _mouse(more.get_global_rect().get_center(), 1, MOUSE_BUTTON_RIGHT)
					await _mouse(more.get_global_rect().get_center(), 0, MOUSE_BUTTON_RIGHT)
					var hidden: Array = row._more.get_children()
					if not hidden.is_empty():
						await _mouse_move(hidden[0].get_global_rect().get_center())
		cs._refresh_all_panels()
		if "--explain" in OS.get_cmdline_user_args(): # the Operator's first-time note (this one saves the profile)
			cs._explain_a_status()
		await get_tree().create_timer(1.0).timeout
	if what == "combat_feedback": # opens Send feedback, types a note and sends it (to user://feedback_webhook.txt's address)
		var fcs := get_tree().current_scene
		while UIState.input_locked:
			await get_tree().create_timer(0.2).timeout
		await FeedbackDialog.open(get_tree())
		await get_tree().create_timer(0.5).timeout
		var dlg: FeedbackDialog = FeedbackDialog._open
		dlg._note.text = "Test note: the Warden's intent icon overlapped its health bar."
		get_viewport().get_texture().get_image().save_png(out.get_basename() + "_form.png")
		dlg._on_send()
		for i in range(40):
			await get_tree().create_timer(0.25, true, false, true).timeout
			if not is_instance_valid(dlg) or dlg._status.text.begins_with("Sent") or dlg._status.text.begins_with("Couldn"):
				break
		print("combat_feedback: ", dlg._status.text if is_instance_valid(dlg) else "closed")
	if what == "combat_enemy_cards": # the mouse on an enemy part with cards, then a right-click: its cards in the middle
		var ecs := get_tree().current_scene
		while not ecs.combat.is_player_turn() or UIState.input_locked:
			await get_tree().create_timer(0.2).timeout
		var foe: MechData = ecs.combat.enemies[0]
		var part: ComponentData = null
		for c in foe.components:
			if c.cards.size() > (part.cards.size() if part != null else 0):
				part = c
		var grid: ChassisGridUI = ecs._panel_for(foe).grid
		var at := grid.component_center_global(part)
		await _mouse_move(at)
		await get_tree().create_timer(0.3).timeout
		if not "--hover-only" in OS.get_cmdline_user_args(): # --hover-only: just the hover (the description box)
			await _mouse(at, 1, MOUSE_BUTTON_RIGHT)
			await _mouse(at, 0, MOUSE_BUTTON_RIGHT)
			if "--keyword" in OS.get_cmdline_user_args(): # the mouse on the first card's first word (a status's rule opens under the cards)
				var shown: Array = ecs._enemy_cards.get_children().filter(func(c): return c is CardUI)
				if not shown.is_empty():
					var lbl: Control = shown[0]._effect_label
					await _mouse_move(lbl.get_global_rect().position + Vector2(10, 8) * shown[0].scale)
		await get_tree().create_timer(0.8).timeout
	if what == "combat_hover": # hovers a card in the fan, then sweeps the mouse across it: which card holds the hover?
		var hcs := get_tree().current_scene
		while not hcs.combat.is_player_turn() or UIState.input_locked:
			await get_tree().create_timer(0.2).timeout
		var cards: Array = hcs.hand_tray.get_children().filter(func(c): return c is CardUI and c.visible)
		var mid: CardUI = cards[1]
		var start: Vector2 = mid.get_global_rect().get_center()
		await _mouse_move(start)
		await get_tree().create_timer(0.4).timeout
		var r: Rect2 = mid.get_global_rect()
		var line := []
		for i in range(11):
			var at := Vector2(r.position.x + r.size.x * (0.04 + 0.092 * i), r.position.y + r.size.y * 0.55)
			await _mouse_move(at)
			await get_tree().create_timer(0.15).timeout
			var held: Array = cards.filter(func(c): return c._hovering)
			var under: Control = get_viewport().gui_get_hovered_control()
			var on_mid := under != null and (under == mid or mid.is_ancestor_of(under))
			line.append("%d%%:%s%s" % [int(4 + 9.2 * i), "MID" if held.has(mid) else ("card%d" % cards.find(held[0]) if not held.is_empty() else "none"), "" if on_mid else "(input elsewhere)"])
		print("combat_hover: ", " ".join(line))
		# then off the raised card, down onto a neighbor's visible part
		var other: CardUI = cards[0] if cards[0] != mid else cards[2]
		var orect: Rect2 = other.get_global_rect()
		var vh: float = get_viewport().get_visible_rect().size.y
		var mr: Rect2 = mid.get_global_rect()
		var to_x := mr.end.x + 16.0 if orect.get_center().x > mr.get_center().x else mr.position.x - 16.0
		var to := Vector2(to_x, minf(orect.end.y, vh) - 20)
		await _mouse_move(to)
		await get_tree().create_timer(0.3).timeout
		print("combat_hover: moved to a neighbor at %s (mid %s, neighbor %s) -> mid hovered %s, neighbor hovered %s, under %s" % [to, mid.get_global_rect(), orect, mid._hovering, other._hovering, get_viewport().gui_get_hovered_control()])
	if what == "combat_retreat": # the first enemy's card parts go Offline, then End Turn: it retreats
		var rcs := get_tree().current_scene
		while not rcs.combat.is_player_turn() or UIState.input_locked:
			await get_tree().create_timer(0.2).timeout
		for c in rcs.combat.enemies[0].components:
			if c.has_cards():
				c.add_status("offline", 1)
		rcs._on_end_turn_pressed()
		await get_tree().create_timer(2.5).timeout
		print("combat_retreat: %s retreated %s, defeated %s" % [rcs.combat.enemies[0].name, rcs.combat.enemies[0].retreated, rcs.combat.enemies[0].is_defeated()])
	if what == "combat_end": # the win screen over the fight
		var ecs := get_tree().current_scene
		ecs.end_screen.show_result(CombatManager.Result.WIN, "Continue", ecs.combat.stats)
		await get_tree().create_timer(1.2).timeout
	if what == "combat_preview":
		_aim_overheating_card()
		await get_tree().create_timer(1.2).timeout
	elif what == "combat_disrupt":
		await _aim_disrupt()
		await get_tree().create_timer(1.2).timeout
	elif what == "combat_play":
		await _play_turns(3)
	elif what == "combat_keys":
		await _key_turns(2)
	elif what == "combat_pad":
		await _pad_test()
	elif what == "refit_drag":
		await _drag_test()
	elif what == "combat_record":
		GameSettings.speed = 3.0
		await _play_turns(int(args[3]) if args.size() > 3 else 15)
		var rec: Dictionary = get_tree().current_scene._record_so_far()
		var f := FileAccess.open(out + ".json", FileAccess.WRITE)
		f.store_string(JSON.stringify(rec))
		f.close()
		var r := FightRecord.replay(JSON.parse_string(JSON.stringify(rec)))
		var cm: CombatManager = get_tree().current_scene.combat
		print("combat_record: %d commands, turn %d, result %s; headless replay: turn %d, result %s, dealt %d vs %d -> %s" % [
			rec["commands"].size(), cm.turn_number, FightRecord.result_name(cm.result), r["turns"], r["result"],
			r["combat"].stats.get_stat("damage_dealt"), cm.stats.get_stat("damage_dealt"),
			"SAME" if r["turns"] == cm.turn_number and r["result"] == FightRecord.result_name(cm.result) and r["combat"].stats.get_stat("damage_dealt") == cm.stats.get_stat("damage_dealt") else "DIFFERENT"])
	get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	if "--feedback-dry" in OS.get_cmdline_user_args():
		_feedback_dry(out)
	get_tree().quit()

## --feedback-dry: what Send feedback would post from this screen (nothing
## is sent): the Discord message to <out>.txt, the zip to <out>.zip.
func _feedback_dry(out: String) -> void:
	var screen := get_tree().current_scene.scene_file_path.get_file().get_basename()
	var ctx := Feedback.context(screen)
	var report: Dictionary = PlaytestReport.snapshot(RunState.run) if RunState.is_active() else {}
	var b := Feedback.bundle("(dry run)", get_viewport().get_texture().get_image(), report, ctx)
	var f := FileAccess.open(out + ".txt", FileAccess.WRITE)
	f.store_string(Feedback.message("(dry run)", str(ctx["where"])))
	f.close()
	f = FileAccess.open(out + ".zip", FileAccess.WRITE)
	f.store_buffer(b["bytes"])
	f.close()
	print("feedback dry run: %s · %d bytes, left out %s" % [ctx["where"], (b["bytes"] as PackedByteArray).size(), b["left_out"]])

## Combat: plays the first affordable attack so the SPENT state shows.
func _play_one_card() -> void:
	var cs := get_tree().current_scene
	if cs == null or not ("combat" in cs) or cs.combat == null:
		return
	var cm: CombatManager = cs.combat
	for card in cm.hand_cards():
		if card.is_attack() and cm.can_play(card):
			var e: MechData = cm.living_enemies()[0]
			cm.play_attack_card(card, e, e.non_destroyed_components()[0])
			return

## combat_preview: heat just under max, an attack hovered and aimed at the
## enemy part with the least HP left.
func _aim_overheating_card() -> void:
	var cs := get_tree().current_scene
	if cs == null or not ("combat" in cs) or cs.combat == null:
		return
	var cm: CombatManager = cs.combat
	for card in cm.hand_cards(): # prime a protocol first (its badge, the glow on the cards it affects)
		if card.protocol() != "" and cm.can_play(card):
			cm.apply(cm.play_command(card, null, null))
			break
	for card in cm.hand_cards():
		if card.is_attack():
			cm.player_mech.current_heat = cm.player_mech.heat_capacity() - cm.effective_cost(card) + 1
			cm.player_mech.add_mech_status("absorb", 5) # status badges, with their stacks
			cm.living_enemies()[0].add_mech_status("deflect", 3)
			cs.player_panel.refresh()
			for ep in cs.enemy_panels:
				ep.refresh()
			var ui: CardUI = cs.hand_tray.card_ui_for(card)
			ui._on_mouse_entered() # lifts it and opens its hint, as a real hover does
			var e: MechData = cm.living_enemies()[0]
			var parts := e.non_destroyed_components()
			parts.sort_custom(func(a, b): return a.current_hp < b.current_hp)
			parts[0].current_hp = mini(parts[0].current_hp, card.damage_min)
			cs.enemy_panels[0].refresh()
			cs._aim_card = card
			cs._set_targeting({"mech": e, "component": parts[0], "panel": cs.enemy_panels[0]})
			return

## combat_disrupt: see the top of this file.
func _aim_disrupt() -> void:
	var cs := get_tree().current_scene
	if cs == null or not ("combat" in cs) or cs.combat == null:
		return
	var cm: CombatManager = cs.combat
	var e: MechData = cm.living_enemies()[0]
	for i in range(40): # the opening reveal plays first
		if not cm.upcoming_enemy_actions(e).is_empty() and not UIState.input_locked:
			break
		await get_tree().create_timer(0.25).timeout
	var counts := {}
	for a in cm.upcoming_enemy_actions(e):
		counts[a["component"]] = int(counts.get(a["component"], 0)) + 1
	var parts: Array = counts.keys()
	parts.sort_custom(func(x, y): return counts[x] > counts[y])
	print("combat_disrupt: ", cm.upcoming_enemy_actions(e).map(func(a): return "%s/%s" % [a["component"].name, a["card"].name]))
	if parts.size() > 1:
		parts[1].add_status("shock", 1)
	cs._refresh_intents()
	for card in cm.hand_cards():
		if card.is_attack() and card.hits > 0 and card.damage_max > 0:
			parts[0].current_hp = mini(parts[0].current_hp, card.damage_min)
			cs.enemy_panels[0].refresh()
			cs._aim_card = card
			cs._set_targeting({"mech": e, "component": parts[0], "panel": cs.enemy_panels[0]})
			print("combat_disrupt: ", card.name, " at ", parts[0].name, " -> ", cm.preview_plan(card, e, parts[0]))
			return

## combat_play: each turn drops every affordable card through the screen's
## drop handler (attacks on the first living enemy part), waits for the hits
## to play out, then presses End Turn and waits out the enemy turn.
func _play_turns(turns: int) -> void:
	var cs := get_tree().current_scene
	if cs == null or not ("combat" in cs) or cs.combat == null:
		print("combat_play: no combat scene")
		return
	var cm: CombatManager = cs.combat
	for n in range(turns):
		var waited := 0
		while not cm.is_game_over() and (not cm.is_player_turn() or UIState.input_locked): # the passive reveal, the enemy turn
			await get_tree().create_timer(0.2).timeout
			waited += 1
			if waited % 50 == 0:
				print("combat_play: still waiting at turn %d (player turn %s, input locked %s, phase %d)" % [cm.turn_number, cm.is_player_turn(), UIState.input_locked, cm.phase])
		if cm.is_game_over():
			break
		for card in cm.hand_cards():
			if not cm.is_player_turn() or cm.is_game_over():
				break
			if not cm.can_play(card) or cm.player_mech.current_heat + cm.effective_cost(card) > cm.player_mech.heat_capacity() or card.protocol() == "reroute":
				continue
			var point := Vector2.ZERO
			if card.is_attack():
				var e: MechData = cm.living_enemies()[0]
				point = cs._grid_for(e).component_center_global(e.non_destroyed_components()[0])
			cs._handle_card_drop(card, point, 999.0)
			while not cm.is_game_over() and (cm.has_pending_attack() or UIState.input_locked):
				await get_tree().create_timer(0.1).timeout
		if cm.is_player_turn():
			cs._on_end_turn_pressed()
		await get_tree().create_timer(0.5).timeout
	while not cm.is_game_over() and UIState.input_locked:
		await get_tree().create_timer(0.2).timeout
	await get_tree().create_timer(1.0).timeout
	print("combat_play: turn %d, result %d, %d commands: %s" % [cm.turn_number, cm.result, cm.command_log.size(), JSON.stringify(cm.command_log)])

## profile_*: frame time (avg and 95th percentile) and draw
## calls, as is and with each experiment switched on.
func _profile() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var root := get_tree().current_scene
	print("profile: %s" % await _measure())
	print("profile, again (noise): %s" % await _measure())
	var terrains := _all(root, "HoloTerrain")
	for t in terrains:
		t._viewport.msaa_3d = Viewport.MSAA_DISABLED
	if not terrains.is_empty():
		print("profile, HoloTerrain without MSAA: %s" % await _measure())
		for t in terrains:
			t._viewport.msaa_3d = Viewport.MSAA_4X
		for t in terrains:
			t._viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		print("profile, HoloTerrain frozen (not rendered): %s" % await _measure())
		for t in terrains:
			t._viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var weather := _all(root, "Rain") + _all(root, "Snow") + _all(root, "Dust")
	for r in weather:
		r.visible = false
		r.set_process(false)
	if not weather.is_empty():
		print("profile, no weather: %s" % await _measure())

func _measure(seconds: float = 6.0) -> String:
	await get_tree().create_timer(1.0).timeout # settle
	var frames: Array[float] = []
	var calls := 0.0
	# GPU time per viewport (the window, and each HoloTerrain's SubViewport):
	# frame time alone is capped by the display on macOS.
	var vps: Array = [get_viewport()]
	for t in _all(get_tree().current_scene, "HoloTerrain"):
		vps.append(t._viewport)
	var gpu := {}
	for vp in vps:
		RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), true)
		gpu[vp] = Vector2.ZERO
	var t0 := Time.get_ticks_usec()
	var last := t0
	while Time.get_ticks_usec() - t0 < int(seconds * 1000000.0):
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		frames.append((now - last) / 1000.0)
		last = now
		calls += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		for vp in vps:
			gpu[vp] += Vector2(RenderingServer.viewport_get_measured_render_time_cpu(vp.get_viewport_rid()), RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid()))
	var n := float(frames.size())
	var avg: float = frames.reduce(func(a, b): return a + b, 0.0) / n
	var sorted := frames.duplicate()
	sorted.sort()
	var gpu_text := PackedStringArray()
	for vp in vps:
		gpu_text.append("%s cpu %.2f / gpu %.2f ms" % ["window" if vp == get_viewport() else "terrain", gpu[vp].x / n, gpu[vp].y / n])
	return "%.2f ms/frame avg (%.0f fps), p95 %.2f ms, %.0f draw calls, render: %s (gpu 0 = the driver has no timestamps; Metal)" % [avg, 1000.0 / avg, sorted[int(n * 0.95)], calls / n, ", ".join(gpu_text)]

func _all(node: Node, cls: String) -> Array:
	var out := []
	if node == null:
		return out
	if node.get_script() != null and node.get_script().get_global_name() == cls:
		out.append(node)
	for c in node.get_children():
		out.append_array(_all(c, cls))
	return out

func _all_menus(node: Node) -> Array:
	var out := []
	if node is SettingsMenu:
		out.append(node)
	for c in node.get_children():
		out.append_array(_all_menus(c))
	return out

## combat_keys: each turn presses the number of every affordable card
## (attacks: Tab once, then Enter), then E.
func _key_turns(turns: int) -> void:
	var cs := get_tree().current_scene
	var cm: CombatManager = cs.combat
	for n in range(turns):
		while not cm.is_game_over() and (not cm.is_player_turn() or UIState.input_locked):
			await get_tree().create_timer(0.2).timeout
		if cm.is_game_over():
			break
		var i := 0
		while i < cs.hand_tray.ordered_cards().size() and cm.is_player_turn():
			var card: CardData = cs.hand_tray.ordered_cards()[i].card
			i += 1
			if not cm.can_play(card) or cm.player_mech.current_heat + cm.effective_cost(card) > cm.player_mech.heat_capacity() or card.protocol() == "reroute":
				continue
			await _key(KEY_1 + i - 1)
			if card.is_attack():
				await _key(KEY_TAB)
				await _key(KEY_ENTER)
			while not cm.is_game_over() and (cm.has_pending_attack() or UIState.input_locked):
				await get_tree().create_timer(0.1).timeout
		await _key(KEY_E)
		await get_tree().create_timer(0.5).timeout
	while not cm.is_game_over() and UIState.input_locked:
		await get_tree().create_timer(0.2).timeout
	print("combat_keys: turn %d, result %d, %d commands: %s" % [cm.turn_number, cm.result, cm.command_log.size(), JSON.stringify(cm.command_log)])

## refit_drag: picks up a part on the mech, turns it with the rotate key,
## and puts it down again with real (faked) mouse and key events; prints
## what the screen did at each step.
func _drag_test() -> void:
	var ws := get_tree().current_scene
	var grid: PackingGrid = null
	for g in ws._grids.keys():
		if ws._grids[g] == RunData.MECH:
			grid = g
	var part: ComponentData = grid.parts[0]
	var at: Vector2 = grid.get_screen_transform() * (grid.cell_pos(part.placed_cells[0]) + Vector2.ONE * grid.cell_size / 2.0)
	await _mouse(at, -1)
	await _mouse(at, 1)
	print("drag_test: pressed %s -> holding %s, steps %d" % [part.name, ws._drag.name if ws._drag else "nothing", ws._drag_steps])
	await _key(GameSettings.key("rotate"))
	print("drag_test: after rotate key -> steps %d" % ws._drag_steps)
	await _mouse(at, 0)
	print("drag_test: after release -> holding %s" % (ws._drag.name if ws._drag else "nothing"))
	if ws._drag != null:
		await _mouse(at, 1)
		await _mouse(at, 0)
		print("drag_test: after second click -> holding %s, part steps %d" % [ws._drag.name if ws._drag else "nothing", part.rotation_steps])
	# a held drag still drops on release (here, into a free spot in Cargo)
	var cargo: PackingGrid = null
	for g in ws._grids.keys():
		if ws._grids[g] == RunData.CARGO:
			cargo = g
	var rel: Vector2i = part.placed_cells[0] - part.offset
	var spot := Vector2i(-99, -99)
	for c in cargo.allowed.keys():
		if spot.x == -99 and ws.run.can_move(part, RunData.CARGO, part.rotation_steps, c - rel):
			spot = c
	var into: Vector2 = cargo.get_screen_transform() * (cargo.cell_pos(spot) + Vector2.ONE * cargo.cell_size / 2.0)
	var start: Vector2 = grid.get_screen_transform() * (grid.cell_pos(part.placed_cells[0]) + Vector2.ONE * grid.cell_size / 2.0)
	await _mouse(start, -1)
	await _mouse(start, 1)
	await _mouse(into, -1)
	await _mouse(into, 0)
	print("drag_test: held drag to Cargo -> holding %s, %s in Cargo: %s (%s)" % [ws._drag.name if ws._drag else "nothing", part.name, ws.run.cargo.items.has(part), ws._message.text])

## Moves the mouse to `at` (viewport pixels).
func _mouse_move(at: Vector2) -> void:
	await _mouse(at, -1)

## Moves the mouse to `at` (button -1), or presses (1) / releases (0) the left (or `index`) button there.
func _mouse(at: Vector2, button: int, index: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	var e: InputEventMouse
	if button < 0:
		e = InputEventMouseMotion.new()
	else:
		e = InputEventMouseButton.new()
		e.button_index = index
		e.pressed = button == 1
	var win := get_tree().root.get_final_transform() * at # viewport -> window pixels
	e.position = win
	e.global_position = win
	Input.warp_mouse(win)
	Input.parse_input_event(e)
	await get_tree().create_timer(0.15).timeout

func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	Input.parse_input_event(e)
	await get_tree().process_frame
	var up := InputEventKey.new()
	up.keycode = code
	up.pressed = false
	Input.parse_input_event(up)
	await get_tree().create_timer(0.15).timeout

func _pad(button: JoyButton) -> void:
	for down in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.device = 0
		ev.button_index = button
		ev.pressed = down
		Input.parse_input_event(ev)
		await get_tree().create_timer(0.1).timeout

func _stick(x: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = 0
	ev.axis = JOY_AXIS_LEFT_X
	ev.axis_value = x
	Input.parse_input_event(ev)

func _pad_test() -> void:
	var cs := get_tree().current_scene
	var cm: CombatManager = cs.combat
	while not cm.is_player_turn() or UIState.input_locked:
		await get_tree().create_timer(0.2).timeout
	await _pad(JOY_BUTTON_RIGHT_SHOULDER)
	print("combat_pad: RB -> aiming %s" % (cs._aim_card.name if cs._aim_card != null else (("picked " + cs._pad_card.name) if cs._pad_card != null else "nothing")))
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	await _pad(JOY_BUTTON_A)
	await get_tree().create_timer(2.0).timeout
	print("combat_pad: A -> %d commands: %s" % [cm.command_log.size(), JSON.stringify(cm.command_log)])
	var before := get_viewport().get_mouse_position()
	_stick(1.0)
	await get_tree().create_timer(0.4).timeout
	_stick(0.0)
	await get_tree().create_timer(0.1).timeout
	print("combat_pad: stick right moved the cursor %s -> %s" % [before, get_viewport().get_mouse_position()])
	await _pad(JOY_BUTTON_RIGHT_SHOULDER)
	await get_tree().create_timer(0.5).timeout


## combat_fx: plays each attack style from a player part to an enemy part and
## back (AttackFx, the scene's own layers), saving a frame every 0.05 s.
func _attack_fx_reel(out: String, styles: Array) -> void:
	var cs = get_tree().current_scene
	DirAccess.make_dir_recursive_absolute(out)
	if styles == ["real"]: # one real attack card dropped on the enemy's last part, through the screen's drop handler
		var cm: CombatManager = cs.combat
		while not cm.is_player_turn() or UIState.input_locked:
			await get_tree().create_timer(0.2).timeout
		var cards := cm.hand_cards().filter(func(c): return c.is_attack() and cm.can_play(c))
		var melee := func(c): return AttackFxData.style_for(c, cm.player_mech.get_component(c.owner_component_id)) in ["slash", "smash"]
		cards.sort_custom(func(x, y): return not melee.call(x) and melee.call(y)) # ranged first
		for card in cards:
				var e: MechData = cm.living_enemies()[0]
				var tgt: ComponentData = e.non_destroyed_components()[-1]
				var src := cm.player_mech.get_component(card.owner_component_id)
				print("real: %s from %s at %s -> %s at %s" % [card.id, src.id, cs._grid_for(cm.player_mech).component_center_global(src), tgt.id, cs._grid_for(e).component_center_global(tgt)])
				cs._handle_card_drop(card, cs._grid_for(e).component_center_global(tgt), 999.0)
				for f in range(30):
					await RenderingServer.frame_post_draw
					get_viewport().get_texture().get_image().save_png("%s/real_%02d.png" % [out, f])
					await get_tree().create_timer(0.04).timeout
				return
		return
	if styles.is_empty():
		styles = ["shot", "burst", "missile", "swarm", "mortar", "spray:fire", "spray:acid", "spray:frost", "spray:steam", "slash", "smash", "beam:electric", "beam:laser", "beam:heat", "beam:nova"]
	var enemy: MechData = cs.combat.enemies[0]
	# from a real weapon (a part with an attack card) to a part on the other mech
	var weapon := func(m: MechData) -> ComponentData:
		for c in m.non_destroyed_components():
			if c.cards.any(func(k): return k.is_attack()):
				return c
		return m.non_destroyed_components()[0]
	var mine: ComponentData = weapon.call(cs.player_mech)
	var theirs: ComponentData = weapon.call(enemy)
	for style in styles:
		for who in ["player", "enemy"]:
			var from_mech: MechData = cs.player_mech if who == "player" else enemy
			var to_mech: MechData = enemy if who == "player" else cs.player_mech
			var from_part := mine if who == "player" else theirs
			var to_part: ComponentData = enemy.non_destroyed_components()[-1] if who == "player" else cs.player_mech.non_destroyed_components()[-1]
			var layer: AttackFx = cs.attack_fx
			var from: Vector2 = cs._grid_for(from_mech).component_center_global(from_part)
			var to: Vector2 = cs._grid_for(to_mech).component_center_global(to_part)
			print("reel %s %s: %s -> %s" % [style, who, from, to])
			var hits := 3 if style.begins_with("burst") or style.begins_with("swarm") or style.begins_with("beam") else 1
			var frame := 0
			var tag: String = style.replace(":", "_") + "_" + who
			for i in range(hits):
				var t: float = layer.launch(style, from, to, cs._fx_scale(from_mech), cs._fx_scale(to_mech), i)
				var landed := false
				var start := Time.get_ticks_msec()
				while true:
					await RenderingServer.frame_post_draw
					var el := (Time.get_ticks_msec() - start) / 1000.0
					if not landed and el >= t:
						layer.land(style, to, cs._fx_scale(to_mech))
						landed = true
					get_viewport().get_texture().get_image().save_png("%s/%s_%02d.png" % [out, tag, frame])
					frame += 1
					await get_tree().create_timer(0.05).timeout
					if el > t + (0.15 if i < hits - 1 else 0.7):
						break
			layer.stop_loops()
			await get_tree().create_timer(0.3).timeout
	print("attack fx frames in ", out)


# ---------- coop_run ----------

var _frame := 0

func _snap(out: String, label: String) -> void:
	await get_tree().process_frame
	var path := "%s/%02d_%s.png" % [out, _frame, label]
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)
	_frame += 1

## A 2-pilot co-op run at `stop`, hosted here (Ash), Vex's moves put in on
## the host as if they'd sent them.
func _coop_run(out: String, stop: String) -> void:
	print("coop_run ", stop, " -> ", out)
	DirAccess.make_dir_recursive_absolute(out)
	SaveGame.disabled = true
	Profile.saving_off = true
	var split := "--split" in OS.get_cmdline_user_args()
	var run := RunData.new(GameData.sector("shipyard"), GameData.player_mech("bastion"), 12345, GameData.mission("assault").duplicate(true))
	run.pilots[0].name = "Ash"
	run.add_pilot(GameData.player_mech("redline"), 0, "Vex")
	if "--partner-refit" in OS.get_cmdline_user_args(): # Vex is at their own opening refit (a parts order)
		run.as_pilot(1, func(): run.orders = {"offer": ["requisition"], "chosen": "requisition", "steps": [], "opening_refit": true})
	match stop:
		"event":
			run.current_node_id = run.available_nodes()[0]
			run.phase = RunData.PHASE_EVENT
			run.event = {"id": "live_relay", "step": "", "resolved": false, "result": ""}
		"reward":
			run.choose_node(run.available_nodes()[0])
			run.fight_won()
		"refit":
			run.phase = RunData.PHASE_REFIT
			run.each_pilot(func(): run.cargo.add(run.new_part("autocannon")))
		"repair":
			run.choose_node(run.available_nodes()[0])
			for c in run.pilot(0).mech.components:
				c.current_hp = maxi(1, c.current_hp / 2)
			run._open_repair()
		"shop":
			run.choose_node(run.available_nodes()[0])
			run.phase = RunData.PHASE_SHOP
			run.each_pilot(func():
				run._stock_shop()
				run.add_scraps(200))
		"debrief":
			run.pilot(1).mech.components[0].current_hp = 0
			run.eject()
	var t := LocalTransport.new(24991)
	t.host(4)
	var sync := CoopSync.new(t, "k0")
	sync.ui = true
	sync.report_dir = ""
	sync.host_start(run, ["k0", "k1"])
	CoopSession.transport = t
	CoopSession.sync = sync
	RunState.run = sync.run
	run = sync.run
	if stop == "debrief":
		RunState.last_run = run
		RunState.run = null
		var d: Node = load(RunState.DEBRIEF).instantiate()
		get_tree().root.add_child.call_deferred(d)
		get_tree().set_deferred("current_scene", d)
		await get_tree().create_timer(2.0).timeout
		await _snap(out, "debrief")
		return
	var inst: Node = load(RunState.PHASE_SCENES[run.phase]).instantiate() # beside this node (a scene change would free it)
	get_tree().root.add_child.call_deferred(inst)
	get_tree().set_deferred("current_scene", inst)
	await get_tree().create_timer(2.5).timeout
	var vex := func(cmd: Dictionary): sync._sequence(1, cmd)
	match stop:
		"map":
			var opts := run.available_nodes()
			if "--partner-refit" in OS.get_cmdline_user_args(): # Ash votes and waits on Vex's refit
				get_tree().current_scene._on_node_pressed(opts[0])
				await get_tree().create_timer(0.5).timeout
				await _snap(out, "waiting_on_refit")
				return
			vex.call({"type": "vote", "kind": "node", "pick": opts[1 if split and opts.size() > 1 else 0]})
			await get_tree().create_timer(0.4).timeout
			await _snap(out, "vex_voted")
			get_tree().current_scene._on_node_pressed(opts[0])
			for i in range(8):
				await get_tree().create_timer(0.3).timeout
				await _snap(out, "roll")
		"event":
			var vis := RunEvents.visible_choices(run)
			vex.call({"type": "vote", "kind": "event", "pick": vis[1 if split and vis.size() > 1 else 0]["index"]})
			await get_tree().create_timer(0.4).timeout
			await _snap(out, "vex_voted")
			get_tree().current_scene._choose(vis[0]["index"])
			for i in range(6):
				await get_tree().create_timer(0.35).timeout
				await _snap(out, "roll")
			get_tree().current_scene._on_continue()
			await get_tree().create_timer(0.5).timeout
			await _snap(out, "ash_ready")
			run.as_pilot(1, func(): pass)
			vex.call({"type": "ready"})
		_:
			await _snap(out, "stop")
			var scr = get_tree().current_scene
			if scr.has_method("_on_leave"):
				scr._leave_armed = true
				scr._on_leave()
			else:
				scr._on_continue()
			await get_tree().create_timer(0.6).timeout
			await _snap(out, "ash_ready")
			run.as_pilot(1, run.own_leave)
			vex.call({"type": "ready", "state": RunSave.pilot_to_dict(run, 1, true)})
	await get_tree().create_timer(3.0).timeout
	await _snap(out, "after")
	print("phase now: %s, node %d, path %s" % [RunState.run.phase if RunState.run != null else "-", RunState.run.current_node_id if RunState.run != null else -1, RunState.run.path if RunState.run != null else []])
