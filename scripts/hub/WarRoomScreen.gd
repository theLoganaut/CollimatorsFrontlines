extends Control
## The War Room: the pixel-art bunker (assets/warroom/, 624×390 art drawn
## ×ART_SCALE onto the game's 1152×720 logical canvas, centered on the
## aspect-expanded screen). The room is one background plus a piece of art
## per station (Hotspot), stacked back to front: the three wall bays, the
## back-corner units, the War Table, then the front-corner stations. Live
## content is drawn on the art: the mechs as holograms on the Hangar pads,
## today's dailies on the Directives glass, the sectors on the table, and
## the Memorial Wall's trophies (Profile.memorial_points).
##
## Hovering a station outlines it and projects its HoloLabel from a fixed
## emitter on it. Clicking the War Table zooms the room in on the table's
## glass and dims it, then the theater (WarMap, generated from the sector
## seed) rises out of the table as a 3D hologram (SectorMapView). Picking a
## location projects its glass pop-up from its marker; Launch starts a run
## and fades to that location's map. The other stations open their own screens; the Research
## Bay waits for unlocks.
##
## Three views (Logan, 2026-11-11): the center (the three bays, the War
## Table, the Discord sign), the left wall (Research Bay, Info Bay) and the
## right wall (Livery Bay, Pilot Log), each drawn straight on. The camera
## pans between them: the arrows at the screen's edges, the view_left /
## view_right keys (A / D, and the arrow keys) or the gamepad's bumpers.
## Stations run a little ahead of their wall while it pans (parallax).

const BASE := Vector2(1152, 720)
const ART := "res://assets/warroom/"
const ART_SCALE := 1152.0 / 624.0
const TOP_BAR_H := TopBar.HEIGHT
const ZOOM_TIME := 0.6
const ZOOM_FILL := 0.9 # share of the free screen the table's glass fills when zoomed in
const ZOOM_DIM := 0.86 # how dark the room gets behind the hologram
const STATION_ZOOM_MAX := 3.0 # how far the camera pushes in on a station as its screen opens
const MEMORIAL_SLOTS := 14
const PAN_TIME := 0.38
const PARALLAX := 36.0 # how far ahead of its wall a station runs mid-pan, in logical pixels
## Views left to right: index -> [backdrop art (empty: the room), what's there].
const VIEWS := {
	-1: ["wall_left.png", "Research Bay  ·  Info Bay"],
	0: ["", "War Room"],
	1: ["wall_right.png", "Livery Bay  ·  Pilot Log"],
}

## [id, title, subtitle, art file, rect in room-art pixels (empty: the art
##  is a room-sized layer, cut to what it covers), label emitter in
##  room-art pixels, which way the label grows, view (-1 left wall, 0 center,
##  1 right wall)]. Back to front.
const STATIONS := [
	["memorial_wall", "Memorial Wall", "The corrupted Collimators you've faced.", "memorial_wall_empty.png", Rect2(67, 124, 118, 115), Vector2(126, 124), "up", 0],
	["hangar", "Hangar", "Pick your mech and loadout.", "hangar.png", Rect2(231, 124, 164, 115), Vector2(313, 124), "up", 0],
	["directives", "Directives", "Today's three goals. Earn Chips.", "directives.png", Rect2(437, 124, 120, 116), Vector2(497, 124), "up", 0],
	["discord", "Join the Discord!", "Meet other pilots, report bugs, see what's coming.", "discord_sign.png", Rect2(292, 62, 90, 46), Vector2(376, 91), "right", 0],
	["war_table", "War Table", "Sector Select: pick where to drop in.", "war_table.png", Rect2(203.7, 216.7, 216.6, 114.8), Vector2(418, 255), "right", 0],
	["research_bay", "Research Bay", "Permanent unlocks, paid in Chips.", "research_bay.png", Rect2(), Vector2(116, 98), "up", -1],
	["info_bay", "Info Bay", "Browse every component and status.", "info_bay.png", Rect2(), Vector2(513, 155), "up", -1],
	["livery_bay", "Livery Bay", "Paint schemes, paid in Chips.", "livery_bay.png", Rect2(), Vector2(126, 110), "up", 1],
	["pilot_log", "Pilot Log", "Your stats and mission history.", "pilot_log.png", Rect2(), Vector2(504, 129), "up", 1],
]
## The "Join the Discord!" sign hanging over Bay 2 (Logan, 2026-10-15; in
## STATIONS, its art made in art_src/discord_sign/): clicking it opens the
## server's invite (a permanent one) in the browser.
const DISCORD_INVITE := "https://discord.gg/52vMbtkZtN"
## Where each station goes (the Research Bay has no unlocks yet).
const STATION_SCENES := {
	"hangar": "res://scenes/HangarScreen.tscn", "directives": "res://scenes/DirectivesScreen.tscn",
	"pilot_log": "res://scenes/PilotLogScreen.tscn", "memorial_wall": "res://scenes/MemorialWallScreen.tscn",
	"info_bay": "res://scenes/InfoBayScreen.tscn", "livery_bay": "res://scenes/LiveryBayScreen.tscn",
}
## The table's glass (war_table.png pixels): the sectors show on it, and
## the camera zooms in to it.
const TABLE_GLASS := Rect2(20, 6, 228, 73)
## How tall a sector's pin stands on the table's glass (logical pixels).
const PIN_H := 14.0
## Hangar pads (hangar.png pixels): x of each pad's centre, the pads' floor
## line, and hologram height. Mechs left to right.
const HANGAR_PADS := [["redline", 57.0], ["bastion", 124.0], ["jackal", 191.0]]
const HANGAR_PAD_FLOOR := 126.0
const HANGAR_HOLO_H := 62.0
## The dailies' rows on the Directives glass (directives.png pixels).
const DIRECTIVE_ROWS := Rect2(23, 36, 74, 57)
const OPERATOR_RECT := Rect2(256, 604, 640, 104)

var room: Control
var table: Hotspot
var sector_map: SectorMapView
var war_map: WarMap
var popup: LocationPopup
var settings_menu: SettingsMenu
var _stations: Dictionary = {} # id -> Hotspot
var _station_view: Dictionary = {} # id -> view index
var _views: Dictionary = {} # view index -> Control (0 is `room`)
var _fronts: Dictionary = {} # view index -> the Control its stations stand in (runs ahead in a pan)
var _labels: Dictionary = {} # view index -> HoloLabel
var _view: int = 0 # the view the camera rests on
var _pan: float = 0.0 # where the camera is, in views (between two mid-pan)
var _pan_tw: Tween
var _pan_goal: float = 0.0 # where the slide under way ends
var _arrow_label: HoloLabel # where an edge arrow turns to, while it's hovered
var _arrow_hover: int = 0 # the hovered arrow (-1 / 1), 0: none
var _arrows: Dictionary = {} # -1 / 1 -> the edge button that pans that way
var _label: HoloLabel # the hovered station's view's label
var _label_owner: Hotspot
var _room_tex: Texture2D
var _floors: Array[Texture2D] = []
var _top_bar: TopBar
var _coop_button: Button
var _coop_panel: CoopLobbyPanel
var _settings_button: SettingsButton
var _build_label: Label # which build this is (BuildInfo), bottom right
## Said instead of the usual line (a saved run closed after an update).
var _operator_override: String = ""
var _back_button: Button
var _daily_button: Button
var _operator: GlassPanel
var _operator_face: OperatorPortrait
var _operator_line: Label
var _operator_tw: Tween
var _operator_dismissed: bool = false
var _dim: Control
var _dim_a: float = 0.0
var _zoomed: bool = false
var _zooming: bool = false
var _time: float = 0.0

static func _art(r: Rect2) -> Rect2:
	return Rect2(r.position * ART_SCALE, r.size * ART_SCALE)

func _ready() -> void:
	UIState.reset()
	get_tree().paused = false
	Audio.music("hub")
	Audio.ambience("hub")
	_room_tex = load(ART + "room.png")
	for f in ["floor_left.png", "floor_right.png"]:
		_floors.append(load(ART + f))
	for v in VIEWS.keys():
		var view := Control.new()
		view.size = BASE
		view.mouse_filter = Control.MOUSE_FILTER_IGNORE
		view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		if v == 0:
			view.draw.connect(_draw_room)
		else:
			var wall_tex: Texture2D = load(ART + VIEWS[v][0])
			view.draw.connect(func(): view.draw_texture_rect(wall_tex, Rect2(Vector2.ZERO, BASE), false))
		add_child(view)
		var front := Control.new()
		front.size = BASE
		front.mouse_filter = Control.MOUSE_FILTER_IGNORE
		view.add_child(front)
		_views[v] = view
		_fronts[v] = front
	room = _views[0]

	var saved := SaveGame.has_save()
	var closed_run := false
	if saved and not SaveGame.problems().is_empty(): # an update removed something it needs
		CrashLog.crumb("run save can't load after an update: %s" % ", ".join(SaveGame.problems()))
		SaveGame.set_aside()
		saved = false
		closed_run = true
	for s in STATIONS:
		var spot := _build_station(s)
		if s[0] == "war_table":
			table = spot
			if saved:
				spot.subtitle = "A mission is in progress."
			spot.pressed.connect(_on_table_pressed)
		elif STATION_SCENES.has(s[0]):
			spot.pressed.connect(_open_station.bind(s[0]))
		elif s[0] == "discord":
			spot.pressed.connect(_open_discord)

	_add_holograms(_stations["hangar"])
	_stations["directives"].draw_extra = _draw_dailies
	table.draw_extra = _draw_table_sectors
	_update_memorial()

	for v in _views.keys():
		var lbl := HoloLabel.new()
		lbl.size = BASE
		lbl.bounds = Rect2(6, TOP_BAR_H + 6, BASE.x - 12, BASE.y - TOP_BAR_H - 12)
		_views[v].add_child(lbl)
		_labels[v] = lbl
	_label = _labels[0]

	if closed_run:
		_operator_override = "Your last sortie was logged on an older build and can't be picked up after the update. I've closed it out. Your Chips, record and hangar are untouched."
	_build_operator()
	_build_top_bar()
	# the version stamp reopens the update notes (WhatsNewDialog)
	_build_label = UIKit.label(BuildInfo.label(), 10, Color(Palette.TEXT_MUTED, 0.7))
	_build_label.mouse_filter = Control.MOUSE_FILTER_STOP
	_build_label.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_build_label.tooltip_text = "What's new in this update, and what's coming next"
	_build_label.mouse_entered.connect(func(): _build_label.add_theme_color_override("font_color", Palette.LINK))
	_build_label.mouse_exited.connect(func(): _build_label.add_theme_color_override("font_color", Color(Palette.TEXT_MUTED, 0.7)))
	_build_label.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT and not Tutorial.active:
			WhatsNewDialog.open(get_tree()))
	add_child(_build_label)

	# the room darkens behind the table's hologram
	_dim = Control.new()
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim.draw.connect(func(): _dim.draw_rect(Rect2(Vector2.ZERO, _dim.size), Color(0.0, 0.01, 0.02, _dim_a), true))
	add_child(_dim)
	move_child(_dim, _views[1].get_index() + 1)

	war_map = WarMap.generate(Profile.sector_seed, GameData.sectors())
	sector_map = SectorMapView.new()
	sector_map.visible = false
	sector_map.location_chosen.connect(_on_location_chosen)
	add_child(sector_map)
	_setup_sector_map()

	_back_button = GlassPanel.button("◀  War Room", 13)
	_back_button.custom_minimum_size = Vector2(130, 36)
	_back_button.visible = false
	_back_button.pressed.connect(_zoom_out)
	add_child(_back_button)
	_daily_button = GlassPanel.button("Daily Operation", 13, false, Palette.LINK)
	_daily_button.custom_minimum_size = Vector2(130, 36)
	_daily_button.visible = false
	_daily_button.tooltip_text = "Today's mission: the same for every pilot, one scored attempt."
	_daily_button.pressed.connect(_on_daily)
	add_child(_daily_button)
	_coop_panel = CoopLobbyPanel.new()
	_coop_panel.visible = CoopSession.active() # back in the War Room with a lobby open
	_coop_panel.pick_location.connect(func():
		_coop_panel.visible = false
		_zoom_in())
	add_child(_coop_panel)
	CoopSession.lobby_changed.connect(_on_coop_lobby)
	CoopSession.joined_lobby.connect(func(): # joined from Steam while here: show the lobby
		_coop_panel.visible = true
		_coop_panel._rebuild()
		_place_coop_panel.call_deferred())
	CoopSession.session_ended.connect(func(_why): _on_coop_lobby())

	for dir in [-1, 1]:
		var arrow := GlassPanel.button("", 18)
		arrow.custom_minimum_size = Vector2(40, 88)
		arrow.focus_mode = Control.FOCUS_NONE
		arrow.pressed.connect(_pan_by.bind(dir))
		arrow.mouse_entered.connect(_show_arrow_label.bind(dir))
		arrow.mouse_exited.connect(_hide_arrow_label.bind(dir))
		add_child(arrow)
		_arrows[dir] = arrow
	_arrow_label = HoloLabel.new()
	add_child(_arrow_label)
	_update_arrows()

	popup = LocationPopup.new()
	popup.z_index = 300
	popup.launch_pressed.connect(_on_launch)
	popup.daily_launch_pressed.connect(_on_daily_launch)
	popup.continue_pressed.connect(_on_continue_run)
	popup.abandon_pressed.connect(_on_abandon_run)
	popup.closed.connect(func(): sector_map.selected_id = "")
	add_child(popup)

	settings_menu = SettingsMenu.new()
	settings_menu.z_index = 400
	add_child(settings_menu)
	settings_menu.set_restart_action("") # nothing to restart or eject from here
	_settings_button.pressed.connect(settings_menu.open)

	get_viewport().size_changed.connect(_layout)
	_layout()
	Tutorial.base_named.connect(_on_base_named)
	if Profile.base_name == "" and not Tutorial.active:
		_operator.visible = false # one Operator at a time: his War Room line waits for the name
		Tutorial.ask_base_name() # offers training after, if it's due
	elif not Tutorial.active and not Profile.tutorial_done and not saved:
		Tutorial.offer()
	elif not Tutorial.active and WhatsNewDialog.unread():
		(func(): WhatsNewDialog.open(get_tree())).call_deferred() # pops up once after an update
	if Profile.runs == 0 and not Profile.tutorial_done:
		WhatsNewDialog.mark_read() # a new pilot didn't update from anything
	if _operator_held():
		_operator.visible = false
	Tutorial.finished.connect(_on_base_named) # training skipped or done: his line can play
	var spots := _stations.duplicate() # each station, for training's tour of the room
	spots["table"] = table
	Tutorial.reached("war_room", spots)
	Tutorial.advanced.connect(_follow_tutorial)
	_follow_tutorial()
	Gamepad.handler = self

func _exit_tree() -> void:
	if Gamepad.handler == self:
		Gamepad.handler = null

func _process(delta: float) -> void:
	_time += delta
	if not _zoomed:
		table.queue_redraw() # the sector beacons pulse

func _layout() -> void:
	var screen: Vector2 = get_viewport_rect().size
	size = screen
	if not _zoomed and not _zooming:
		_apply_pan()
	else:
		var z := _zoom_target(screen)
		room.scale = Vector2(z[0], z[0])
		room.position = z[1]
		_place_sector_map()
	_dim.position = Vector2(0, TOP_BAR_H)
	_dim.size = Vector2(screen.x, screen.y - TOP_BAR_H)
	_back_button.position = Vector2(16, TOP_BAR_H + 12)
	_place_coop_panel()
	_daily_button.position = Vector2(16, TOP_BAR_H + 56)
	var mid := TOP_BAR_H + (screen.y - TOP_BAR_H) / 2.0
	for dir in _arrows.keys():
		var arrow: Button = _arrows[dir]
		arrow.size = arrow.get_combined_minimum_size()
		arrow.position = Vector2(12.0 if dir < 0 else screen.x - arrow.size.x - 12.0, mid - arrow.size.y / 2.0).floor()
	_arrow_label.size = screen
	_arrow_label.bounds = Rect2(6, TOP_BAR_H + 6, screen.x - 12, screen.y - TOP_BAR_H - 12)
	_operator.position = Vector2((screen.x - OPERATOR_RECT.size.x) / 2.0, screen.y - OPERATOR_RECT.size.y - 12.0).floor()
	popup.size = screen
	settings_menu.size = screen
	_build_label.position = screen - _build_label.get_minimum_size() - Vector2(10, 6)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Palette.BG, true)

## The room behind every station, and the plating over its corner trenches.
func _draw_room() -> void:
	var r := Rect2(Vector2.ZERO, BASE)
	room.draw_texture_rect(_room_tex, r, false)
	for f in _floors:
		room.draw_texture_rect(f, r, false)

# ---------- panning between the views ----------

## The room's scale and position at rest: it covers the whole screen (no bars
## at the sides on a wide screen), cropping a little top and bottom instead.
func _rest_scale() -> float:
	var screen: Vector2 = get_viewport_rect().size
	return maxf(screen.x / BASE.x, screen.y / BASE.y)

func _rest_origin() -> Vector2:
	return ((get_viewport_rect().size - BASE * _rest_scale()) / 2.0).floor()

## Puts every view where the camera is: side by side on a loop (past the
## right wall comes the left one), and only those in shot showing. Stations
## run ahead of their wall by up to PARALLAX while it moves. Each view's
## label keeps to the part of it that's on screen.
func _apply_pan() -> void:
	var screen: Vector2 = get_viewport_rect().size
	var k := _rest_scale()
	var origin := _rest_origin()
	var shown := Rect2((Vector2(6, TOP_BAR_H + 6) - origin) / k, (screen - Vector2(12, TOP_BAR_H + 12)) / k)
	for v in _views.keys():
		var off := wrapf(float(v) - _pan, -1.5, 1.5)
		var view: Control = _views[v]
		view.scale = Vector2(k, k)
		view.position = Vector2(origin.x + off * BASE.x * k, origin.y).round()
		view.visible = absf(off) < 0.999
		(_fronts[v] as Control).position.x = roundf(off * PARALLAX)
		(_labels[v] as HoloLabel).bounds = shown

func _pan_by(dir: int) -> void:
	_slide(dir)

## Turns the camera to view `v` the short way round (`now`: no slide).
## Returns the slide's tween, or null.
func _pan_to(v: int, now: bool = false) -> Tween:
	return _slide(wrapi(v - _view, -1, 2), now)

## Slides the camera `steps` views to the right (negative: left), looping.
func _slide(steps: int, now: bool = false) -> Tween:
	if steps == 0 or _zoomed or _zooming or SceneRouter.is_busy():
		return null
	_view = wrapi(_view + steps, -1, 2)
	_set_stations_interactive(false)
	_update_arrows()
	CrashLog.crumb("war room view %d" % _view)
	var from := _pan
	if _pan_tw != null and _pan_tw.is_valid():
		_pan_tw.kill()
		from = _pan # mid-slide: carry on from where the camera is
	var to := roundf(from) + steps if absf(from - roundf(from)) < 0.001 else _pan_goal + steps
	_pan_goal = to
	if now or GameSettings.reduce_motion:
		_end_slide()
		return null
	Audio.play("holo", 0.03, -8.0)
	_pan_tw = create_tween()
	_pan_tw.tween_method(_set_pan, from, to, PAN_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_pan_tw.tween_callback(_end_slide)
	return _pan_tw

func _end_slide() -> void:
	_pan = float(_view)
	_pan_goal = _pan
	_apply_pan()
	_set_stations_interactive(true)

func _set_pan(p: float) -> void:
	_pan = p
	_apply_pan()

## The edge arrows (they loop round); hovering one projects where it turns to.
func _update_arrows() -> void:
	for dir in _arrows.keys():
		var arrow: Button = _arrows[dir]
		arrow.visible = not _zoomed and not _zooming
		arrow.text = "◀" if dir < 0 else "▶"
	if _arrow_hover != 0:
		_show_arrow_label(_arrow_hover)

## A holo label beamed from the hovered arrow's inner edge, level with it.
func _show_arrow_label(dir: int) -> void:
	_arrow_hover = dir
	var arrow: Button = _arrows[dir]
	if not arrow.visible:
		_arrow_label.hide_label()
		return
	var to: int = wrapi(_view + dir, -1, 2)
	var r := arrow.get_rect()
	var at := Vector2(r.end.x + 2.0 if dir < 0 else r.position.x - 2.0, r.get_center().y)
	var key := GameSettings.key_label("view_left" if dir < 0 else "view_right")
	_arrow_label.show_for(at, "right" if dir < 0 else "left", VIEWS[to][1], ["Turn %s  (%s)" % ["left" if dir < 0 else "right", key]])

func _hide_arrow_label(dir: int) -> void:
	if _arrow_hover == dir:
		_arrow_hover = 0
		_arrow_label.hide_label()

func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo or Tutorial.active:
		return
	if GameSettings.is_key(k, "view_left") or k.keycode == KEY_LEFT:
		_pan_by(-1)
	elif GameSettings.is_key(k, "view_right") or k.keycode == KEY_RIGHT:
		_pan_by(1)
	else:
		return
	get_viewport().set_input_as_handled()

## Gamepad: the bumpers pan (Gamepad.handler).
func pad_button(b: JoyButton) -> bool:
	if Tutorial.active or _zoomed or _zooming:
		return false
	if b == JOY_BUTTON_LEFT_SHOULDER or b == JOY_BUTTON_RIGHT_SHOULDER:
		_pan_by(-1 if b == JOY_BUTTON_LEFT_SHOULDER else 1)
		return true
	return false

## Training's tour of the room: the camera turns to the wall of the station
## it's talking about, then the coach rings it where it now stands.
func _follow_tutorial() -> void:
	if not Tutorial.active or Tutorial.step >= Tutorial.STEPS.size():
		return
	var st: Array = Tutorial.STEPS[Tutorial.step]
	if st[0] != "war_room":
		return
	var v: int = _station_view.get(st[1], 0)
	if v == _view:
		return
	Tutorial.away() # no box at the old spot while the camera turns
	var tw := _pan_to(v)
	if tw != null:
		await tw.finished
	var spots := _stations.duplicate()
	spots["table"] = table
	Tutorial.reached("war_room", spots)

# ---------- building ----------

func _build_station(s: Array) -> Hotspot:
	var tex: Texture2D = load(ART + s[3])
	var art_rect: Rect2 = s[4]
	var region := Rect2()
	if not art_rect.has_area(): # a room-sized layer: just the part it covers
		region = Rect2(tex.get_image().get_used_rect())
		art_rect = region
	var spot := Hotspot.new()
	spot.setup(s[0], s[1], s[2], s[0] in ["war_table", "discord"] or STATION_SCENES.has(s[0]), tex, _art(art_rect), region)
	spot.anchor = (s[5] as Vector2) * ART_SCALE
	spot.label_dir = s[6]
	spot.hover_changed.connect(_on_station_hover.bind(spot))
	var view: int = s[7]
	_fronts[view].add_child(spot)
	_stations[s[0]] = spot
	_station_view[s[0]] = view
	return spot

## The mechs stand on the Hangar's pads as holograms; the one you'll
## launch in burns brighter.
func _add_holograms(hangar: Hotspot) -> void:
	var k := hangar.size.x / hangar.texture.get_width()
	for pad in HANGAR_PADS:
		var tex := MechArt.player_front(pad[0])
		if tex == null:
			continue
		var used := tex.get_image().get_used_rect()
		var atlas := AtlasTexture.new()
		atlas.atlas = tex
		atlas.region = Rect2(used)
		var h := HANGAR_HOLO_H * k
		var w := h * used.size.x / used.size.y
		var holo := TextureRect.new()
		holo.texture = atlas
		holo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		holo.stretch_mode = TextureRect.STRETCH_SCALE
		holo.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holo.size = Vector2(w, h)
		holo.position = Vector2(pad[1] * k - w / 2.0, HANGAR_PAD_FLOOR * k - h)
		holo.material = MechArt.hologram_material(0.9 if pad[0] == Profile.mech else 0.6)
		hangar.add_child(holo)

## Trophies appear on the Memorial Wall as Memorial points build up.
func _update_memorial() -> void:
	var wall: Hotspot = _stations["memorial_wall"]
	var img := wall.texture.get_image()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	for i in range(Meta.memorial_trophies(Profile.memorial_points, MEMORIAL_SLOTS)):
		var slot: Texture2D = load(ART + "memorial/slot_%02d.png" % i)
		if slot == null:
			continue
		var s_img := slot.get_image()
		if s_img.is_compressed():
			s_img.decompress()
		s_img.convert(Image.FORMAT_RGBA8)
		img.blend_rect(s_img, Rect2i(Vector2i.ZERO, s_img.get_size()), Vector2i.ZERO)
	wall.set_texture(ImageTexture.create_from_image(img))

## Today's directives on the glass board: text, then progress or DONE.
func _draw_dailies(spot: Hotspot) -> void:
	var k := spot.size.x / spot.texture.get_width()
	var rows := Rect2(DIRECTIVE_ROWS.position * k, DIRECTIVE_ROWS.size * k)
	var today := Profile.todays_directives()
	var font := get_theme_default_font()
	var fs := 9
	var row_h := rows.size.y / 3.0
	var i := 0
	for id in today["ids"]:
		var d := Meta.directive(id)
		if d.is_empty():
			continue
		var done: bool = (today["done"] as Array).has(id)
		var right := "DONE" if done else "%d/%d" % [int(today["progress"].get(id, 0)), Meta.directive_goal(d)]
		var rw := font.get_string_size(right, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var y := rows.position.y + row_h * i + fs + 1.0
		var text := _fit(font, Meta.directive_text(d), fs, rows.size.x - rw - 6.0)
		spot.draw_string(font, Vector2(rows.position.x, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(Palette.REACTOR, 0.95))
		spot.draw_string(font, Vector2(rows.end.x - rw, y), right, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Palette.OK if done else Palette.LINK)
		i += 1

## `text` cut to `width` with an ellipsis.
static func _fit(font: Font, text: String, fs: int, width: float) -> String:
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x <= width:
		return text
	while text.length() > 1 and font.get_string_size(text + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > width:
		text = text.substr(0, text.length() - 1)
	return text.strip_edges() + "…"

## The table's glass in its own coordinates.
func _glass_local(spot: Hotspot) -> Rect2:
	var k := spot.size.x / spot.texture.get_width()
	return Rect2(TABLE_GLASS.position * k, TABLE_GLASS.size * k)

## The sectors as beacons on the table's glass (the zoomed-in sector map
## takes over when the camera moves in).
func _draw_table_sectors(spot: Hotspot) -> void:
	if _zoomed or _zooming:
		return
	var glass := _glass_local(spot)
	# the theater squeezed into the glass's lower part, so each site's name stands on the glass too
	# (Logan, 2026-11-11: no front line across it; the names stayed on the glass)
	var inner := Rect2(glass.position + glass.size * Vector2(0.16, 0.52), glass.size * Vector2(0.68, 0.36))
	var font := get_theme_default_font()
	var c := Palette.HARDPOINT
	for i in range(GameData.sectors().size()):
		var loc: Dictionary = GameData.sectors()[i]
		var p := inner.position + (war_map.sites.get(loc["id"], Vector2(0.5, 0.5)) as Vector2) * inner.size
		var pulse := 0.5 + 0.5 * sin(_time * 2.5 + float(i) * 1.7)
		spot.draw_set_transform(p, 0.0, Vector2(1.0, 0.42)) # rings lie flat on the glass
		spot.draw_arc(Vector2.ZERO, 12.0 + pulse * 4.0, 0.0, TAU, 32, Color(c, 0.35 * (1.0 - pulse)), 2.0, true)
		spot.draw_arc(Vector2.ZERO, 11.0, 0.0, TAU, 32, c, 2.0, true)
		spot.draw_set_transform_matrix(Transform2D.IDENTITY)
		spot.draw_line(p, p - Vector2(0, PIN_H), Color(c, 0.3), 4.0)
		spot.draw_line(p, p - Vector2(0, PIN_H), Color(c, 0.75), 1.0)
		spot.draw_rect(Rect2(p - Vector2(3, PIN_H + 6), Vector2(6, 6)), c, true)
		var name := str(loc.get("name", "")).to_upper()
		var w := font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		spot.draw_string(font, p + Vector2(-w / 2.0, -PIN_H - 10), name, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, c)

# ---------- hover labels ----------

func _on_station_hover(hovered: bool, spot: Hotspot) -> void:
	if hovered:
		if _label_owner != null:
			_label.hide_label()
		_label = _labels[_station_view[spot.id]]
		_label_owner = spot
		Audio.play("holo", 0.04, -6.0)
		var info := _label_info(spot)
		_label.show_for(spot.anchor, spot.label_dir, spot.title, info[0], info[1], info[2])
	elif _label_owner == spot:
		_label_owner = null
		_label.hide_label()

## [detail lines, tag, tag color] for a station's label.
func _label_info(spot: Hotspot) -> Array:
	var lines: Array = [spot.subtitle]
	var tag := ""
	var tag_color := Palette.REACTOR
	match spot.id:
		"memorial_wall":
			lines.append("Trophies: %d / %d" % [Meta.memorial_trophies(Profile.memorial_points, MEMORIAL_SLOTS), MEMORIAL_SLOTS])
		"hangar":
			lines.append("Ready to launch: %s" % Profile.mech.capitalize())
		"directives":
			var today := Profile.todays_directives()
			lines.append("%d of %d done today" % [(today["done"] as Array).size(), (today["ids"] as Array).size()])
		"pilot_log":
			lines.append("Missions %d  ·  Clears %d" % [Profile.runs, Profile.clears])
		"livery_bay":
			lines.append("Chips: %s" % HubScreen._thousands(Profile.chips))
		"war_table":
			tag = "CONTINUE MISSION" if SaveGame.has_save() else "START MISSION"
			tag_color = Palette.HARDPOINT
	if not spot.enabled:
		tag = "NOT BUILT YET"
		tag_color = Palette.TEXT_MUTED
	return [lines, tag, tag_color]

func _set_stations_interactive(v: bool) -> void:
	for spot in _stations.values():
		(spot as Hotspot).interactive = v
	if not v:
		_label_owner = null
		for lbl in _labels.values():
			(lbl as HoloLabel).hide_label()

func _build_operator() -> void:
	var r := OPERATOR_RECT
	_operator = GlassPanel.new()
	_operator.size = r.size # placed on the screen's bottom edge (_layout), over whichever view
	add_child(_operator)
	_operator_face = OperatorPortrait.new()
	_operator_face.position = Vector2(10, 10)
	_operator_face.size = Vector2(76, r.size.y - 20)
	_operator.add_child(_operator_face)
	var who := UIKit.label("OPERATOR  ·  SECURE CHANNEL", 10, Color("b9d8d4"))
	who.position = Vector2(100, 10)
	_operator.add_child(who)
	var said := _operator_override if _operator_override != "" else Operator.line(Profile.last_report, Profile.runs, SaveGame.summary() if SaveGame.has_save() else {})
	_operator_line = UIKit.label(said, 14, Color("eefcfa"), true)
	_operator_line.position = Vector2(100, 30)
	_operator_line.size = Vector2(r.size.x - 100 - 124, r.size.y - 40)
	_operator_line.visible_ratio = 0.0
	_operator.add_child(_operator_line)
	var cont := GlassPanel.button("Continue", 13)
	cont.size = Vector2(98, 34)
	cont.position = Vector2(r.size.x - 110, r.size.y - 46)
	cont.pressed.connect(_dismiss_operator)
	_operator.add_child(cont)
	_operator_talk()

## His line comes in over the channel a few letters at a time.
func _operator_talk() -> void:
	var n := _operator_line.text.length()
	if n == 0:
		_operator_line.visible_ratio = 1.0
		return
	_operator_face.talking = true
	_operator_tw = create_tween()
	var tw := _operator_tw
	tw.tween_interval(0.35)
	tw.tween_property(_operator_line, "visible_ratio", 1.0, clampf(n / 45.0, 0.6, 2.6))
	tw.tween_callback(func(): _operator_face.talking = false)

func _dismiss_operator() -> void:
	if _operator_line.visible_ratio < 1.0: # first click finishes the line
		_operator_tw.kill()
		_operator_line.visible_ratio = 1.0
		_operator_face.talking = false
		return
	_operator_dismissed = true
	_operator.visible = false

func _build_top_bar() -> void:
	# the title is the base's name (Profile.base_name); click it to rename
	_top_bar = TopBar.make(self, "Home Base")
	_top_bar.clickable_title(func(): if not Tutorial.active: Tutorial.ask_base_name(), "Rename the base")
	var row := _top_bar.row
	_on_base_named()
	# the update notes and roadmap (WhatsNewDialog; Logan, 2026-10-16: the
	# version stamp alone was too easy to miss)
	var notes := GlassPanel.button("Patch Notes", 12, false, Palette.LINK)
	notes.custom_minimum_size = Vector2(110, TopBar.CHIP_H)
	notes.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	notes.focus_mode = Control.FOCUS_NONE
	notes.tooltip_text = "What's new in this update, and what's coming next"
	notes.pressed.connect(func():
		if not Tutorial.active:
			Audio.play("ui")
			WhatsNewDialog.open(get_tree()))
	row.add_child(notes)
	row.add_child(FeedbackDialog.button())
	row.add_child(UIKit.spacer())
	# the co-op lobby (Phase 21.7; hidden on the demo, demo.json "coop": false)
	if GameData.coop_enabled():
		_coop_button = GlassPanel.button("Co-op", 12, false, Palette.LINK)
		_coop_button.custom_minimum_size = Vector2(96, TopBar.CHIP_H)
		_coop_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_coop_button.focus_mode = Control.FOCUS_NONE
		_coop_button.tooltip_text = "Play a run with up to 3 friends"
		_coop_button.pressed.connect(func():
			if not Tutorial.active:
				Audio.play("ui")
				_coop_panel.toggle()
				_place_coop_panel())
		row.add_child(_coop_button)
	row.add_child(TopBar.chip(_bar_label("%s Chips" % HubScreen._thousands(Profile.chips), 14, Palette.SCRAPS), Palette.SCRAPS))
	_settings_button = SettingsButton.new()
	_settings_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_settings_button)

## One Operator at a time (Logan, 2026-10-16): his War Room line waits while
## training is offered or under way, coached by the Tutorial's own box.
func _operator_held() -> bool:
	return Tutorial.busy() or (not Profile.tutorial_done and not SaveGame.has_save())

func _on_base_named() -> void:
	_top_bar.set_title(Profile.base_name if Profile.base_name.strip_edges() != "" else "Home Base")
	if _operator != null and not _operator.visible and not _operator_dismissed and not _zoomed and not _operator_held():
		_operator.visible = true # held back while the base was being named
		_operator_talk()

func _bar_label(text: String, font_size: int, c: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", c)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return l

# ---------- zoom into the table / sector map ----------

## The table's glass in room coordinates.
func _glass_rect() -> Rect2:
	var g := _glass_local(table)
	return Rect2(table.position + g.position, g.size)

## [scale, room position] that puts the War Table's glass in the middle of
## the space under the top bar, filling ZOOM_FILL of it.
func _zoom_target(screen: Vector2) -> Array:
	var t := _glass_rect()
	var free := Vector2(screen.x, screen.y - TOP_BAR_H)
	var s := minf(free.x * ZOOM_FILL / t.size.x, free.y * ZOOM_FILL / t.size.y)
	var center := Vector2(screen.x / 2.0, TOP_BAR_H + free.y / 2.0)
	return [s, center - t.get_center() * s]

## The hologram fills the screen under the top bar.
func _place_sector_map() -> void:
	var screen: Vector2 = get_viewport_rect().size
	sector_map.position = Vector2(0, TOP_BAR_H)
	sector_map.size = Vector2(screen.x, screen.y - TOP_BAR_H)

## The locations on the map and this roll's mission at each. Training
## shows one: a simulated mission at the Shipyard (Logan, 2026-10-14).
var _map_training = null # whether the map was set up for training (null: not yet)

func _setup_sector_map() -> void:
	if _map_training == Tutorial.active:
		return
	_map_training = Tutorial.active
	var missions := {}
	var locations: Array = GameData.sectors()
	if Tutorial.active:
		var training := GameData.mission(Tutorial.TRAINING_MISSION)
		var where: String = training.get("location", "")
		locations = locations.filter(func(l): return l["id"] == where)
		missions[where] = training
	else:
		var rolled := Profile.sector_missions()
		for loc_id in rolled.keys():
			missions[loc_id] = GameData.mission(rolled[loc_id])
	sector_map.setup(locations, missions, war_map)

func _set_dim(a: float) -> void:
	_dim_a = a
	_dim.queue_redraw()

func _zoom_in() -> void:
	if _zoomed or _zooming:
		return
	_zooming = true
	Tutorial.event("table_opened")
	_setup_sector_map() # training may have started since the room opened
	_set_stations_interactive(false)
	_update_arrows()
	_arrow_label.hide_label()
	table.queue_redraw()
	var z := _zoom_target(get_viewport_rect().size)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(room, "scale", Vector2(z[0], z[0]), ZOOM_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(room, "position", z[1], ZOOM_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(_operator, "modulate:a", 0.0, ZOOM_TIME * 0.6)
	tw.tween_method(_set_dim, _dim_a, ZOOM_DIM, ZOOM_TIME).set_delay(ZOOM_TIME * 0.3)
	await tw.finished
	_zooming = false
	_zoomed = true
	_operator.visible = false
	_place_sector_map()
	sector_map.visible = true
	Audio.play("holo", 0.02, -2.0)
	_back_button.visible = true
	_daily_button.visible = not Tutorial.active and not SaveGame.has_save() # a run in progress comes first
	await sector_map.project_in().finished
	Tutorial.reached("sector_map", {"map": sector_map.marker_rects(), "keep_clear": [_back_button]})

func _zoom_out() -> void:
	if not _zoomed or _zooming:
		return
	_zooming = true
	_zoomed = false
	popup.close()
	sector_map.visible = false
	_back_button.visible = false
	_daily_button.visible = false
	var screen: Vector2 = get_viewport_rect().size
	_operator.visible = not _operator_dismissed and not _operator_held()
	var tw := create_tween().set_parallel(true)
	tw.tween_property(room, "scale", Vector2.ONE * _rest_scale(), ZOOM_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(room, "position", _rest_origin(), ZOOM_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(_operator, "modulate:a", 1.0, ZOOM_TIME).set_delay(ZOOM_TIME * 0.3)
	tw.tween_method(_set_dim, _dim_a, 0.0, ZOOM_TIME * 0.7)
	await tw.finished
	_zooming = false
	_set_stations_interactive(true)
	_update_arrows()
	table.queue_redraw()

## The camera pushes in on the station while the screen fades, so its
## screen opens as a step into that part of the room.
func _open_station(id: String) -> void:
	if SceneRouter.is_busy() or _zooming or _zoomed:
		return
	_zooming = true
	_set_stations_interactive(false)
	for arrow in _arrows.values():
		(arrow as Button).visible = false
	var spot: Hotspot = _stations[id]
	var view: Control = _views[_station_view[id]]
	var r := Rect2(spot.position, spot.size)
	var screen: Vector2 = get_viewport_rect().size
	var free := Vector2(screen.x, screen.y - TOP_BAR_H)
	var s := minf(STATION_ZOOM_MAX, minf(free.x / r.size.x, free.y / r.size.y))
	var center := Vector2(screen.x / 2.0, TOP_BAR_H + free.y / 2.0)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(view, "scale", Vector2(s, s), SceneRouter.FADE_OUT + 0.1).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.tween_property(view, "position", center - r.get_center() * s, SceneRouter.FADE_OUT + 0.1).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.tween_property(_operator, "modulate:a", 0.0, 0.2)
	SceneRouter.go(STATION_SCENES[id])

func _open_discord() -> void:
	if _zooming or _zoomed or SceneRouter.is_busy():
		return
	Audio.play("ui")
	CrashLog.crumb("open Discord invite")
	OS.shell_open(DISCORD_INVITE)

## With a saved run, the table offers to continue it instead of a new one.
func _on_table_pressed() -> void:
	if CoopSession.active(): # a co-op lobby: the host picks a new location (the saved run goes from the lobby)
		_zoom_in()
	elif SaveGame.has_save():
		popup.open_continue(SaveGame.summary())
	else:
		_zoom_in()

func _on_continue_run() -> void:
	if SceneRouter.is_busy():
		return
	if RunState.continue_run():
		RunState.advance()
	else:
		SaveGame.clear() # unreadable save: start fresh
		popup.close()

func _on_abandon_run() -> void:
	if SceneRouter.is_busy():
		return
	if RunState.continue_run():
		RunState.run.eject()
		RunState.advance() # -> debrief
	else:
		SaveGame.clear()
		popup.close()

func _on_location_chosen(location: Dictionary) -> void:
	var mission: Dictionary = GameData.mission(Tutorial.TRAINING_MISSION) if Tutorial.active else Profile.sector_mission(location["id"])
	sector_map.selected_id = location["id"]
	var uv: Vector2 = war_map.sites.get(location["id"], Vector2(0.5, 0.5))
	popup.open(location, mission, sector_map.anchor_for(location["id"]), WarMap.grid_ref(uv))
	if CoopSession.active():
		CoopSession.set_plan({"location": location.get("name", ""), "mission": mission.get("name", "")})
		_coop_popup()
	elif Profile.is_deployed(Profile.mech) and not popup._continue_mode: # out with a co-op group (Hangar: pick another)
		popup._primary.text = "%s is Deployed (co-op)" % Profile.mech.capitalize()
		popup._primary.disabled = true
		popup._primary.tooltip_text = "Your %s is on %s's unfinished co-op run. Pick another mech in the Hangar." % [Profile.mech.capitalize(), Profile.deployed[Profile.mech].get("host_name", "a group")]
	Tutorial.event("location_opened")
	Tutorial.reached("popup", {"launch": popup._primary, "keep_clear": [popup._panel]})

## The Daily Operation's pop-up, beamed from its location's marker.
func _on_daily() -> void:
	var d := Daily.setup(Meta.today())
	sector_map.selected_id = d["location_id"]
	popup.open_daily(d, sector_map.anchor_for(d["location_id"]))

func _on_daily_launch() -> void:
	if SceneRouter.is_busy() or Profile.daily_played_today():
		return
	RunState.start_daily()
	RunState.advance()

func _on_launch(location: Dictionary) -> void:
	if SceneRouter.is_busy():
		return
	if CoopSession.active(): # the group's run: CoopSession starts it on every machine
		if CoopSession.is_host() and CoopSession.launch_blocker() == "":
			CoopSession.launch(location.get("id", ""), popup.seed_value(), "", popup.threat_value())
		return
	if Profile.is_deployed(Profile.mech) and not Tutorial.active:
		return
	RunState.start_run(location.get("id", ""), popup.seed_value(), Tutorial.TRAINING_MISSION if Tutorial.active else "", popup.threat_value())
	Tutorial.event("launched")
	RunState.advance()

# ---------- co-op lobby ----------

func _place_coop_panel() -> void:
	if _coop_panel == null:
		return
	_coop_panel.reset_size()
	var screen := get_viewport_rect().size
	_coop_panel.position = Vector2(screen.x - _coop_panel.size.x - 16, TOP_BAR_H + 10)

func _on_coop_lobby() -> void:
	if _coop_button != null:
		_coop_button.text = "Co-op (%d/%d)" % [CoopSession.lobby.size(), CoopSession.MAX_PILOTS] if CoopSession.active() else "Co-op"
	_place_coop_panel.call_deferred()
	if popup != null and popup.visible:
		_coop_popup()

## The pop-up in a co-op lobby: the host's Launch starts the group's run once
## everyone's ready; a guest only looks.
func _coop_popup() -> void:
	if not CoopSession.active() or popup._continue_mode or popup._daily_mode:
		return
	var blocker := CoopSession.launch_blocker()
	if CoopSession.is_host():
		popup._primary.text = "Launch co-op" if blocker == "" else blocker
		popup._primary.disabled = blocker != ""
	else:
		popup._primary.text = "The host launches"
		popup._primary.disabled = true
