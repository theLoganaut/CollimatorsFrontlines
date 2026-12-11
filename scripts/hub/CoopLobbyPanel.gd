class_name CoopLobbyPanel
extends PanelContainer
## The War Room's co-op lobby (Frontlines Co-op, Phase 21.7): a glass panel
## under the top bar's Co-op button. Before a session: host one (Steam, or a
## local one between two windows while Steam isn't up) or join a local one.
## In a lobby: up to 4 seats (name, mech, Ready), this pilot's mech and Ready,
## and for the host Invite, Kick, continuing the saved co-op run, and what
## to do next (pick the location on the War Table; the pop-up's Launch starts
## the run for everyone). Guests see where the host is looking.

signal pick_location() ## the host wants the War Table

const W := 400.0

var _body: VBoxContainer

func _ready() -> void:
	var style := GlassPanel.panel_style(GlassPanel.HOLO, 14.0)
	style.bg_color.a = maxf(style.bg_color.a, 0.93)
	add_theme_stylebox_override("panel", style)
	custom_minimum_size = Vector2(W, 0)
	z_index = 40
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 8)
	add_child(_body)
	CoopSession.lobby_changed.connect(_rebuild)
	CoopSession.session_ended.connect(func(_why): _rebuild())
	CoopSession.failed.connect(_on_failed)
	_rebuild()

func toggle() -> void:
	visible = not visible
	if visible:
		_rebuild()

func _clear() -> void:
	for c in _body.get_children():
		c.queue_free()

func _title(text: String) -> void:
	var t := UIKit.label(text, 17, GlassPanel.HOLO)
	_body.add_child(t)

func _note(text: String, color: Color = Palette.TEXT_MUTED) -> Label:
	var l := UIKit.label(text, 13, color, true)
	l.custom_minimum_size = Vector2(W - 28, 0)
	_body.add_child(l)
	return l

func _button(text: String, f: Callable, accent: Color = GlassPanel.HOLO, on: bool = false) -> Button:
	var b := GlassPanel.button(text, 13, on, accent)
	b.custom_minimum_size = Vector2(0, 34)
	b.pressed.connect(func(): Audio.play("ui"); f.call())
	return b

func _rebuild() -> void:
	if _body == null:
		return
	_clear()
	if not CoopSession.active():
		_build_start()
	else:
		_build_lobby()
	reset_size()

func _build_start() -> void:
	_title("CO-OP")
	_note("Up to 4 pilots, each with their own mech, Cargo and Scraps. You play your turns at the same time, and support cards work on partners.")
	if SteamService.available:
		_body.add_child(_button("Host a co-op run", CoopSession.host_steam))
		_note("Friends join from your invite or from their Steam friends list.")
	else:
		_note("Steam isn't running: co-op over Steam needs it. A local session joins two windows on this computer.", Palette.WARNING)
	if not SteamService.available or OS.is_debug_build():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var h := _button("Host local", CoopSession.host_local)
		h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(h)
		var j := _button("Join local", func(): CoopSession.join_local())
		j.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(j)
		_body.add_child(row)
	var deployed: Array = Profile.deployed.keys()
	if not deployed.is_empty():
		_note("Deployed with a co-op group: %s. Those mechs wait for that group's run." % ", ".join(deployed.map(func(id): return _mech_name(id))), Palette.WARNING)

func _build_lobby() -> void:
	var lobby: Array = CoopSession.lobby
	var host := CoopSession.is_host()
	_title("CO-OP LOBBY  ·  %d/%d" % [lobby.size(), CoopSession.MAX_PILOTS])
	if lobby.is_empty():
		_note("Connecting…")
		_body.add_child(_button("Leave", CoopSession.leave, Palette.DANGER))
		return
	var continuing: Array = CoopSession.continuing
	if not continuing.is_empty():
		var s := SaveGame.summary(true) if host else {}
		_note("Continuing the saved co-op run%s. The same pilots have to be here." % ((" (%s)" % s.get("location", "")) if s.has("location") else ""), Palette.LINK)
	for i in range(CoopSession.MAX_PILOTS):
		_body.add_child(_seat_row(i, lobby[i] if i < lobby.size() else {}))
	var me := _my_seat()
	if me >= 0 and continuing.is_empty():
		_body.add_child(_my_controls(lobby[me]))
	if not CoopSession.plan.is_empty():
		var p: Dictionary = CoopSession.plan
		_note("%s: %s%s" % ["You picked" if host else "%s is looking at" % lobby[0]["name"], p.get("location", ""),
			("  ·  " + str(p.get("mission", ""))) if p.has("mission") else ""], Palette.TEXT)
	var blocker := CoopSession.launch_blocker()
	if host:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		if CoopSession.can_invite():
			var inv := _button("Invite friends", CoopSession.invite)
			inv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(inv)
		if continuing.is_empty() and SaveGame.has_save(true):
			var cont := _button("Continue saved run", CoopSession.continue_saved, Palette.LINK)
			cont.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(cont)
		if row.get_child_count() > 0:
			_body.add_child(row)
		if not continuing.is_empty():
			var go := _button("Launch the saved run", func(): CoopSession.launch(""), Palette.OK)
			go.disabled = blocker != ""
			_body.add_child(go)
		else:
			_body.add_child(_button("Pick the location on the War Table", func(): pick_location.emit(), Palette.OK))
	if blocker != "":
		_note(blocker + ".")
	elif not host:
		_note("Everyone's ready. %s launches from the War Table." % lobby[0]["name"])
	_body.add_child(_button("Close the lobby" if host else "Leave the lobby", CoopSession.leave, Palette.DANGER))

func _my_seat() -> int:
	for i in range(CoopSession.lobby.size()):
		if str(CoopSession.lobby[i].get("key", "")) == CoopSession.my_key:
			return i
	return 0 if CoopSession.is_host() else -1

func _seat_row(i: int, s: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var dot := ColorRect.new()
	dot.color = Palette.pilot_color(i) if not s.is_empty() else Palette.TEXT_MUTED.darkened(0.4)
	dot.custom_minimum_size = Vector2(6, 26)
	row.add_child(dot)
	if s.is_empty():
		row.add_child(UIKit.label("Open seat", 13, Palette.TEXT_MUTED))
		return row
	var mine := i == _my_seat()
	var name := UIKit.label("%s%s%s" % [s.get("name", "Pilot"), " (you)" if mine else "", "  ·  host" if i == 0 else ""], 14, Palette.pilot_color(i))
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name)
	if CoopSession.continuing.is_empty():
		row.add_child(UIKit.label(_mech_name(str(s.get("mech", ""))), 13, Palette.TEXT))
	var ready: bool = s.get("ready", false)
	row.add_child(UIKit.label("READY" if ready else "…", 12, Palette.OK if ready else Palette.TEXT_MUTED))
	if CoopSession.is_host() and i > 0:
		var kick := GlassPanel.button("Kick", 11, false, Palette.DANGER)
		kick.custom_minimum_size = Vector2(46, 24)
		kick.pressed.connect(func(): CoopSession.kick(i))
		row.add_child(kick)
	return row

## This pilot's mech (the free ones: a mech Deployed with another group stays
## out) and Ready.
func _my_controls(s: Dictionary) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.add_child(UIKit.label("Your mech:", 13, Palette.TEXT_MUTED))
	var picked := str(s.get("mech", Profile.mech))
	for id in GameData.PLAYER_MECHS:
		var b := GlassPanel.button(_mech_name(id), 12, id == picked)
		b.custom_minimum_size = Vector2(78, 28)
		b.disabled = Profile.is_deployed(id)
		if b.disabled:
			b.tooltip_text = "Deployed with %s's co-op run" % Profile.deployed[id].get("host_name", "another")
		b.pressed.connect(func(): CoopSession.pick(id, Profile.loadouts.get(id, []), false))
		row.add_child(b)
	box.add_child(row)
	var ready: bool = s.get("ready", false)
	var r := _button("Not ready" if ready else "Ready", func(): CoopSession.pick(picked, Profile.loadouts.get(picked, []), not ready),
		Palette.TEXT_MUTED if ready else Palette.OK, ready)
	r.disabled = Profile.is_deployed(picked)
	box.add_child(r)
	if Profile.is_deployed(picked):
		var l := UIKit.label("Your %s is Deployed with another group: pick another mech." % _mech_name(picked), 12, Palette.WARNING, true)
		l.custom_minimum_size = Vector2(W - 28, 0)
		box.add_child(l)
	return box

func _mech_name(id: String) -> String:
	var m := GameData.player_mech(id) if GameData.PLAYER_MECHS.has(id) else null
	return m.name if m != null else id.capitalize()

func _on_failed(why: String) -> void:
	var text: String = {"version": "That lobby runs a different build of the game.", "full": "That lobby is full.",
		"kicked": "The host sent you out of the lobby.", "steam": "Steam couldn't open the lobby."}.get(why, "Couldn't connect (%s)." % why)
	visible = true
	_rebuild()
	_note(text, Palette.DANGER)
