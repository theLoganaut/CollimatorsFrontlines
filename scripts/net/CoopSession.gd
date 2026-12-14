extends Node
## Autoload. The co-op session the game is in (Frontlines Co-op): the lobby
## before a run (who's in, which mech each brings, who's ready), then the
## run itself through CoopSync. Screens read `lobby` and `sync` and listen to
## the signals; the lobby screen is the War Room's (Phase 21.7).
##
## Connection: Steam (a friends-only lobby; a friend joins from an invite or
## the friends list, heard here as Steam's join_requested) or, for working on
## it, LocalTransport between two windows on one computer:
## FRONTLINES_COOP_LOCAL=host or =join (FRONTLINES_COOP_NAME names the pilot;
## FRONTLINES_COOP_AUTO=<location id> readies both and launches there).
##
## Lobby messages (before the run): a guest sends {"t": "pick", "mech",
## "loadout", "ready"}; the host keeps the seats and sends everyone
## {"t": "lobby", "seats", "continuing"}. A saved co-op run can be continued
## only by the same pilots (their keys are in the save).

signal lobby_changed()
## A guest's first word from the host: they're in the lobby (the War Room opens its panel).
signal joined_lobby()
signal run_started()
signal session_ended(why: String)
## Couldn't host or join ("version": another build; "full"; "steam"...).
signal failed(why: String)

const MAX_PILOTS := 4

var transport: CoopTransport
var sync: CoopSync
## [{key, id, name, mech, loadout, ready}] by seat, the host first.
var lobby: Array = []
## The host continues a saved co-op run (its pilots' keys), or [] for a new one.
var continuing: Array = []
## What the host is looking at on the War Table, shown to the guests:
## {location, mission, threat} names, or {} while they haven't picked.
var plan: Dictionary = {}
var my_key: String = ""
var my_name: String = ""
## Joined from Steam and not shown the lobby yet.
var _to_lobby: bool = false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS # the connection keeps going under a menu or in the background
	var local := OS.get_environment("FRONTLINES_COOP_LOCAL")
	if local == "host":
		host_local.call_deferred()
	elif local == "join":
		join_local.call_deferred()
	if OS.get_environment("FRONTLINES_COOP_AUTO") != "": # two-window testing: ready up, and the host launches (at FRONTLINES_COOP_AUTO's location) once everyone is
		lobby_changed.connect(_auto)
		Profile.saving_off = true # both windows share one profile: nothing saved, nothing Deployed
		SaveGame.disabled = true
	var steam := SteamService.api()
	if steam != null:
		steam.join_requested.connect(func(lobby_id, _friend): _join_from_steam(lobby_id))
		var launched := CoopTransport.launch_lobby(OS.get_cmdline_args())
		if launched != 0: # the game was closed when the invite was accepted
			_join_from_steam.call_deferred(launched)

## A join from Steam (an invite, the friends list or the launch arguments):
## once the host answers, the pilot is taken to the War Room's lobby.
func _join_from_steam(lobby_id: int) -> void:
	if in_run():
		toast("Finish or leave this co-op run to join another", Palette.WARNING)
		return
	if active():
		leave() # one lobby at a time: the one just accepted wins
	CrashLog.crumb("Co-op: joining lobby %d from Steam" % lobby_id)
	_to_lobby = true
	join_steam(lobby_id)

## Brings a pilot who joined from Steam to the War Room, where the lobby is.
## A solo run in progress is saved at its last stop, so leaving a screen
## costs at most the fight on it; the toast says so.
func _show_lobby() -> void:
	_to_lobby = false
	var scene := get_tree().current_scene
	var path := scene.scene_file_path if scene != null else ""
	if path == SceneRouter.WAR_ROOM or path.get_file().begins_with("TrismegIntro"):
		return # the War Room shows it, now or once the intro ends
	if RunState.run != null and not in_run():
		toast("Joined %s's lobby: your solo run is saved at its last stop" % (str(lobby[0].get("name", "the host")) if not lobby.is_empty() else "the host"), Palette.OK)
	SceneRouter.go(SceneRouter.WAR_ROOM)

func _process(_delta: float) -> void:
	if transport != null:
		transport.poll()

func active() -> bool:
	return transport != null and transport.is_open()

func in_run() -> bool:
	return sync != null and sync.run != null

func is_host() -> bool:
	return transport != null and transport.is_host()

# ---------- connecting ----------

func host_steam() -> void:
	_open(SteamTransport.new(), str(SteamService.user_id), SteamService.user_name)
	transport.host(MAX_PILOTS)

func join_steam(lobby_id: int) -> void:
	if active():
		return
	_open(SteamTransport.new(), str(SteamService.user_id), SteamService.user_name)
	transport.join(lobby_id)

func host_local() -> void:
	_open(LocalTransport.new(), _local_name("Host"), _local_name("Host"))
	transport.host(MAX_PILOTS)

func join_local(address: String = "127.0.0.1") -> void:
	_open(LocalTransport.new(), _local_name("Guest"), _local_name("Guest"))
	transport.join(address)

## Steam's invite dialog (Steam only).
func invite() -> void:
	if transport is SteamTransport:
		(transport as SteamTransport).invite_friends()

## Whether friends can be invited (a Steam lobby; a local one can't).
func can_invite() -> bool:
	return transport is SteamTransport

## The host sends a guest away (before the run).
func kick(seat: int) -> void:
	if not is_host() or in_run() or seat <= 0 or seat >= lobby.size():
		return
	var id := int(lobby[seat]["id"])
	transport.send(id, {"t": "kick"})
	lobby.remove_at(seat)
	_send_lobby()

## The host shows the guests what it's picking on the War Table.
func set_plan(p: Dictionary) -> void:
	if is_host() and not in_run():
		plan = p
		_send_lobby()

func leave() -> void:
	if transport != null:
		transport.close()
	_reset("left")

func _local_name(fallback: String) -> String:
	var n := OS.get_environment("FRONTLINES_COOP_NAME")
	return n if n != "" else fallback

func _open(t: CoopTransport, key: String, name: String) -> void:
	leave()
	transport = t
	my_key = key
	my_name = name
	sync = CoopSync.new(t, key)
	sync.ui = true # the combat screen steps fights
	sync.save_run = func(r): SaveGame.save(r)
	sync.ended.connect(_on_ended)
	sync.started.connect(_on_started)
	sync.paused_for.connect(func(seat):
		_dropped = sync.pilot_name(seat)
		toast("%s lost connection" % _dropped, Palette.WARNING))
	sync.resumed.connect(func():
		if _dropped != "":
			toast("%s is back" % _dropped, Palette.OK)
		_dropped = "")
	sync.desync_written.connect(_send_desync)
	sync.released.connect(func(seat): toast("%s left the run; the team goes on" % sync.pilot_name(seat), Palette.WARNING))
	lobby_changed.connect(_toast_lobby)
	t.received.connect(_on_lobby_msg)
	t.failed.connect(func(why): failed.emit(why); CrashLog.crumb("Co-op: %s" % why))
	t.hosted.connect(func():
		lobby = [_seat(key, t.my_id, name)]
		CrashLog.crumb("Co-op: hosting")
		lobby_changed.emit())
	t.joined.connect(func():
		t.send(t.host_id, {"t": "pick", "key": key, "name": name, "mech": Profile.mech, "loadout": Profile.loadouts.get(Profile.mech, []), "ready": false}))
	t.peer_left.connect(func(id):
		if not in_run() and is_host():
			lobby = lobby.filter(func(s): return int(s["id"]) != id)
			_send_lobby())

func _seat(key: String, id: int, name: String) -> Dictionary:
	return {"key": key, "id": id, "name": name, "mech": Profile.mech, "loadout": Profile.loadouts.get(Profile.mech, []), "ready": false}

func _reset(why: String) -> void:
	var had := transport != null
	_lobby_names = []
	if had and why == "closed":
		toast("The host closed the session", Palette.WARNING)
	transport = null
	sync = null
	lobby = []
	continuing = []
	plan = {}
	SteamService.update_presence()
	if had:
		session_ended.emit(why)

# ---------- the lobby ----------

## This pilot's mech and loadout for the run, and whether they're ready.
func pick(mech: String, loadout: Array, ready: bool) -> void:
	if transport == null or (Profile.is_deployed(mech) and continuing.is_empty()):
		return
	if is_host():
		lobby[0].merge({"mech": mech, "loadout": loadout, "ready": ready}, true)
		_send_lobby()
	else:
		transport.send(transport.host_id, {"t": "pick", "key": my_key, "name": my_name, "mech": mech, "loadout": loadout, "ready": ready})

## Why the lobby can't launch yet ("" = it can): everyone ready, nobody on a
## Deployed mech, the same pilots as the saved run when continuing.
func launch_blocker() -> String:
	if lobby.size() < 2:
		return "Waiting for another pilot"
	for s in lobby:
		if not s.get("ready", false):
			return "Waiting for %s" % s["name"]
	if not continuing.is_empty():
		var keys := lobby.map(func(s): return str(s["key"]))
		if continuing.any(func(k): return not keys.has(k)):
			return "The saved run needs the same pilots"
	return ""

## The host offers its saved co-op run (the lobby then waits for its pilots).
func continue_saved() -> void:
	if not is_host() or not SaveGame.has_save(true):
		return
	continuing = SaveGame.summary(true).get("pilot_keys", [])
	_send_lobby()

## The host launches: a new run from the lobby, or the saved one.
func launch(location_id: String, seed_value: int = -1, mission_id: String = "", threat: int = 0) -> void:
	if not is_host() or launch_blocker() != "":
		return
	var run: RunData
	var keys: Array = []
	if not continuing.is_empty():
		run = SaveGame.load_run(true)
		if run == null:
			failed.emit("save")
			return
		keys = continuing.duplicate()
	else: # every pilot their own deployment orders, from their own dice
		run = RunState.make_run(location_id, GameData.player_mech(lobby[0]["mech"], lobby[0]["loadout"]), seed_value, mission_id, threat)
		for i in range(1, lobby.size()):
			var s: Dictionary = lobby[i]
			var k := run.add_pilot(GameData.player_mech(s["mech"], s["loadout"]), int(s["id"]), str(s["name"]))
			if not run.mission.get("training", false):
				run.as_pilot(k, func(): DeploymentOrders.offer(run))
		keys = lobby.map(func(s): return str(s["key"]))
	for k in range(run.pilot_count()):
		run.pilots[k].name = str(lobby[k]["name"]) if k < lobby.size() else run.pilots[k].name
	sync.host_start(run, keys)

var _auto_ready := false

func _auto() -> void:
	if in_run() or lobby.is_empty():
		return
	if not _auto_ready:
		_auto_ready = true
		pick(Profile.mech, Profile.loadouts.get(Profile.mech, []), true)
	elif is_host() and lobby.size() >= 2 and launch_blocker() == "":
		var where := OS.get_environment("FRONTLINES_COOP_AUTO")
		launch.call_deferred(where if GameData.sector(where).size() > 0 else "shipyard")

func _send_lobby() -> void:
	if is_host():
		transport.broadcast({"t": "lobby", "seats": lobby, "continuing": continuing, "plan": plan})
		lobby_changed.emit()
		SteamService.update_presence()

func _on_lobby_msg(from: int, m: Dictionary) -> void:
	match str(m.get("t", "")):
		"pick":
			if not is_host() or in_run():
				return
			var seat := -1
			for i in range(lobby.size()):
				if int(lobby[i]["id"]) == from:
					seat = i
			if seat < 0:
				if lobby.size() >= MAX_PILOTS:
					return
				lobby.append({"key": str(m.get("key", "")), "id": from, "name": str(m.get("name", "Pilot"))})
				seat = lobby.size() - 1
			lobby[seat].merge({"name": str(m.get("name", "Pilot")), "mech": str(m.get("mech", "bastion")),
				"loadout": m.get("loadout", []), "ready": bool(m.get("ready", false))}, true)
			# a Steam pilot's key is their Steam id (what Steam says sent it, not what they claim)
			lobby[seat]["key"] = str(from) if transport is SteamTransport else str(m.get("key", m.get("name", from)))
			_send_lobby()
		"lobby":
			if not is_host():
				var first := lobby.is_empty()
				lobby = m.get("seats", [])
				continuing = m.get("continuing", [])
				plan = m.get("plan", {})
				lobby_changed.emit()
				SteamService.update_presence()
				if first:
					joined_lobby.emit()
					if _to_lobby:
						_show_lobby()
		"kick":
			if from == transport.host_id:
				toast("The host removed you from the lobby", Palette.WARNING)
				leave()
				failed.emit("kicked")

func _on_started() -> void:
	var r := sync.run
	RunState.run = r
	var mine: MechData = r.pilot(sync.my_seat).mech
	Profile.deploy(mine.id, transport.host_id, sync.pilot_name(0), str(r.location.get("name", "")))
	CrashLog.crumb("Co-op run: %s, %d pilots, seat %d" % [r.location.get("name", ""), r.pilot_count(), sync.my_seat])
	print("co-op run started: %s, %d pilots, seat %d" % [r.location.get("name", ""), r.pilot_count(), sync.my_seat])
	run_started.emit()
	RunState.advance.call_deferred() # everyone to the run's first screen

func _on_ended(why: String) -> void:
	CrashLog.crumb("Co-op session ended: " + why)
	if in_run() and sync.run.is_over():
		Profile.release(sync.run.pilot(sync.my_seat).mech.id)
	elif in_run() and RunState.run == sync.run:
		RunState.run = null # the host's save has it (a finished run goes on to its debrief)
	_reset(why)

## The run is over here (RunState.end_run, on the way to the debrief): this
## pilot's mech is free again and the group is back in its lobby (the
## connection stays, nobody ready), to go again or leave. Whoever gets there
## first doesn't stop the others: a finished run doesn't wait for anyone.
func finish_run(run: RunData) -> void:
	Profile.release(run.player_mech.id)
	if in_run() and sync.run == run:
		CrashLog.crumb("Co-op run over: back to the lobby")
		sync.reset()
		continuing = []
		plan = {}
		for s in lobby:
			s["ready"] = false
		if is_host():
			_send_lobby()
		else:
			lobby_changed.emit()
		SteamService.update_presence()

# ---------- toasts ----------

## A short line over any screen (who joined, dropped, came back, left).
func toast(text: String, color: Color = Palette.TEXT) -> void:
	if _toasts == null:
		_toasts = VBoxContainer.new()
		_toasts.add_theme_constant_override("separation", 4)
		_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var layer := CanvasLayer.new()
		layer.layer = 90
		add_child(layer)
		layer.add_child(_toasts)
	var chip := PanelContainer.new()
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st := GlassPanel.panel_style(color, 8.0)
	st.bg_color = Color(0.02, 0.05, 0.07, 0.85)
	st.content_margin_left = 14
	st.content_margin_right = 14
	st.content_margin_top = 5
	st.content_margin_bottom = 5
	chip.add_theme_stylebox_override("panel", st)
	var l := UIKit.label(text, 14, color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(l)
	_toasts.add_child(chip)
	_place_toasts.call_deferred()
	var tw := chip.create_tween()
	tw.tween_interval(3.5)
	tw.tween_property(chip, "modulate:a", 0.0, 0.6)
	tw.tween_callback(chip.queue_free)
	tw.tween_callback(_place_toasts)

var _toasts: VBoxContainer
var _lobby_names: Array = []
var _dropped: String = ""

func _place_toasts() -> void:
	if _toasts == null:
		return
	_toasts.reset_size()
	var screen := get_viewport().get_visible_rect().size
	_toasts.position = Vector2(round((screen.x - _toasts.size.x) / 2.0), TopBar.HEIGHT + 8.0)

## Lobby comings and goings, as toasts (not your own).
func _toast_lobby() -> void:
	var names := lobby.map(func(s): return str(s.get("name", "")))
	for nm in names:
		if not _lobby_names.has(nm) and nm != my_name and not _lobby_names.is_empty():
			toast("%s joined the lobby" % nm, Palette.OK)
	for nm in _lobby_names:
		if not names.has(nm) and nm != my_name:
			toast("%s left the lobby" % nm, Palette.WARNING)
	_lobby_names = names

## Desync reports sent this session (a cap, so a bad session can't flood the channel).
var _desyncs_sent: int = 0
const MAX_DESYNC_POSTS := 3

## Sends a desync report to the feedback webhook on its own (Frontlines
## Co-op → Desync checks): every machine posts its side, so both states arrive.
func _send_desync(side: String, file_name: String, text: String) -> void:
	if not Feedback.enabled() or _desyncs_sent >= MAX_DESYNC_POSTS:
		return
	_desyncs_sent += 1
	var files := {file_name: text.to_utf8_buffer()}
	if FileAccess.file_exists(CrashLog.TRAIL):
		files[CrashLog.TRAIL.get_file()] = FileAccess.get_file_as_bytes(CrashLog.TRAIL)
	var zip := Feedback._zip(files)
	var where := str(Feedback.context("co-op").get("where", describe()))
	var content := Feedback.message("Automatic co-op desync report (%s side). %s" % [side, describe()], where).replace("**Feedback**", "**Co-op desync**")
	var mp := Feedback.multipart(content, file_name.get_basename() + ".zip", zip)
	var http := HTTPRequest.new()
	add_child(http)
	http.request_completed.connect(func(result, code, _h, _b):
		CrashLog.crumb("Co-op desync report sent: result %d, HTTP %d" % [result, code])
		http.queue_free())
	if http.request_raw(Feedback.webhook_url(), ["Content-Type: " + mp["content_type"]], HTTPClient.METHOD_POST, mp["body"]) != OK:
		http.queue_free()

## For crash reports and feedback: who's in the session and where it is.
func describe() -> String:
	if transport == null:
		return ""
	var who := lobby.map(func(s): return str(s.get("name", "?")))
	var line := "co-op %s, %s" % ["host" if is_host() else "guest", ", ".join(who)]
	if in_run():
		line += ", seat %d, command %d%s" % [sync.my_seat, sync.n, ", paused" if sync.paused else ""]
	return line
