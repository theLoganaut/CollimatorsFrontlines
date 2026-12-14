extends Node
## Autoload. Player settings, saved to user://settings.cfg and applied on
## load and on every change. They belong to the machine, not the pilot, so
## they aren't in the profile: a new profile keeps them (Claude, 2026-09-30).
## Game speed works through Engine.time_scale, so every animation, tween
## and timer (the enemy crosshair trace, HP countdowns, hit effects) speeds
## up together.
##
## Audio has a bus each for sound effects, music and ambience under Master
## (made here at startup, so no bus layout file is needed); each slider is
## 0 (off) to 1. Colorblind
## mode swaps the status colors for a colorblind-safe set and draws each
## status keeps its own glyph (Palette.draw_status). Reduce
## motion stops screen shake, rain, the holograms' flicker and sway, and
## the crosshair's spin (read where each one moves).

signal changed()

const PATH := "user://settings.cfg"
## Rebindable keys (Logan, 2026-09-30): [action, what it does, default].
## Number keys 1–9 (play a card) and Esc (cancel / settings) stay fixed.
const KEY_ACTIONS := [
	["end_turn", "End turn", KEY_E],
	["fast_forward", "Fast enemy turns (toggle)", KEY_F],
	["log", "Show / hide the combat log", KEY_L],
	["map", "Show / hide the location map (in a fight or at a stop)", KEY_M],
	["next_target", "Next target (Shift: previous)", KEY_TAB],
	["fire", "Fire at the target", KEY_ENTER],
	["rotate", "Rotate a held part", KEY_R],
	["undo", "Undo a move (with Ctrl / Cmd)", KEY_Z],
	["ping", "Co-op: ping the enemy part or map stop under the cursor", KEY_Q],
	["view_left", "War Room: look at the left wall", KEY_A],
	["view_right", "War Room: look at the right wall", KEY_D],
	["feedback", "Send feedback", KEY_F8],
	["screenshot", "Take a screenshot", KEY_F9],
]
## Keys that can't be bound (they already mean something fixed).
const RESERVED_KEYS := [KEY_ESCAPE, KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9,
	KEY_KP_1, KEY_KP_2, KEY_KP_3, KEY_KP_4, KEY_KP_5, KEY_KP_6, KEY_KP_7, KEY_KP_8, KEY_KP_9, KEY_SHIFT, KEY_CTRL, KEY_META, KEY_ALT]
const SPEEDS := [1.0, 1.5, 2.0]
const BUSES := ["SFX", "Music", "Ambience"]

var speed: float = 1.0
var fullscreen: bool = true
var vsync: bool = true
var screen_shake: bool = true
## The combat log starts closed; its button opens it (remembered).
var log_open: bool = false
## The description box shows while hovering; with this on, only while Shift is held too.
var describe_on_shift: bool = false
## One-time Operator notes (the first shop, the first time a status shows up).
var operator_tips: bool = true
var master_volume: float = 1.0
var sfx_volume: float = 0.7
var music_volume: float = 0.5
var ambience_volume: float = 0.5
var colorblind: bool = false
var reduce_motion: bool = false
## Debug (no menu option; Logan asks for it): the Hangar lets every part be
## mounted, seen or not (Profile.part_unlocked). settings.cfg [debug]
## unlock_all_parts=true, or FRONTLINES_UNLOCK_PARTS=1 for one session.
var unlock_all_parts: bool = false
## Debug (no menu option): settings.cfg [debug] reset_achievements=true, or
## FRONTLINES_RESET_ACHIEVEMENTS=1, clears this pilot's achievements on Steam
## and in the game at launch, so they can be earned again while testing.
## SteamService does it and takes the setting back out (once per asking).
var reset_achievements: bool = false
## Gamepad cursor speed (Gamepad): one of PAD_SPEEDS.
var pad_cursor_speed: float = 1.0
const PAD_SPEEDS := [0.6, 1.0, 1.5]
## Text size: 0 Normal, 1 Large (×1.2), 2 Larger (×1.4). Swaps the game's font
## for a bigger cut of it (assets/fonts/README.md), so every label, card and
## drawn string grows at once. Large on a Steam Deck until changed.
var text_size: int = 0
const TEXT_SIZES := [0, 1, 2]
const TEXT_SCALES := [1.0, 1.2, 1.4] # each font's size against Normal (assets/fonts/README.md)
const TEXT_FONTS := ["res://assets/fonts/VT323-Scaled.ttf", "res://assets/fonts/VT323-Scaled-Large.ttf",
	"res://assets/fonts/VT323-Scaled-Larger.ttf"]
var _font_applied: int = 0
## action -> keycode (only the ones changed from KEY_ACTIONS' defaults).
var keys: Dictionary = {}

## The key bound to `action`.
func key(action: String) -> int:
	if keys.has(action):
		return int(keys[action])
	for a in KEY_ACTIONS:
		if a[0] == action:
			return a[2]
	return KEY_NONE

## Whether a pressed key event is `action`'s key (Enter on the keypad counts
## as Enter).
func is_key(event: InputEventKey, action: String) -> bool:
	var k := key(action)
	return event.keycode == k or (k == KEY_ENTER and event.keycode == KEY_KP_ENTER)

## What to press for `action`, as hint text: the bound key, or the gamepad
## button while the pad is in use (Gamepad.using_pad; named as on that pad,
## Gamepad.family). Besides KEY_ACTIONS it knows "cancel" (Esc),
## "inspect" (right-click) and "shift" (Shift).
func key_label(action: String) -> String:
	var pad := get_node_or_null("/root/Gamepad")
	if pad != null and pad.using_pad and PAD_BUTTONS.has(action):
		return pad.button_name(PAD_BUTTONS[action]) # Steam Input's name for the bound button, else the pad's
	if KEYBOARD_ONLY.has(action):
		return KEYBOARD_ONLY[action]
	return OS.get_keycode_string(key(action))

## Gamepad buttons for actions (Gamepad.gd presses them).
const PAD_BUTTONS := {
	"end_turn": JOY_BUTTON_Y, "log": JOY_BUTTON_BACK, "map": JOY_BUTTON_RIGHT_STICK,
	"rotate": JOY_BUTTON_RIGHT_SHOULDER, "undo": JOY_BUTTON_LEFT_SHOULDER,
	"view_left": JOY_BUTTON_LEFT_SHOULDER, "view_right": JOY_BUTTON_RIGHT_SHOULDER,
	"next_target": JOY_BUTTON_DPAD_RIGHT, "fire": JOY_BUTTON_A,
	"cancel": JOY_BUTTON_B, "inspect": JOY_BUTTON_X, "shift": JOY_BUTTON_MAX, # (RT, a trigger)
}
const KEYBOARD_ONLY := {"cancel": "Esc", "inspect": "right-click", "shift": "Shift"}

## A gamepad button's name as printed on a `family` pad ("xbox", "playstation",
## "nintendo", "deck"; Gamepad.family). Godot names the face buttons by where
## they sit (JOY_BUTTON_A is the bottom one: Xbox A, PlayStation Cross,
## Switch B). JOY_BUTTON_MAX stands for the right trigger.
static func pad_button_name(b: int, family: String) -> String:
	var names: Dictionary = PAD_NAMES.get(family, PAD_NAMES["xbox"])
	if b in [JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN]:
		return "D-pad"
	return names.get(b, "?")

const PAD_NAMES := {
	"xbox": {JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
		JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB", JOY_BUTTON_MAX: "RT",
		JOY_BUTTON_BACK: "View", JOY_BUTTON_START: "Menu", JOY_BUTTON_RIGHT_STICK: "RS"},
	"deck": {JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
		JOY_BUTTON_LEFT_SHOULDER: "L1", JOY_BUTTON_RIGHT_SHOULDER: "R1", JOY_BUTTON_MAX: "R2",
		JOY_BUTTON_BACK: "View", JOY_BUTTON_START: "Menu", JOY_BUTTON_RIGHT_STICK: "R3"},
	"playstation": {JOY_BUTTON_A: "Cross", JOY_BUTTON_B: "Circle", JOY_BUTTON_X: "Square", JOY_BUTTON_Y: "Triangle",
		JOY_BUTTON_LEFT_SHOULDER: "L1", JOY_BUTTON_RIGHT_SHOULDER: "R1", JOY_BUTTON_MAX: "R2",
		JOY_BUTTON_BACK: "Share", JOY_BUTTON_START: "Options", JOY_BUTTON_RIGHT_STICK: "R3"},
	"nintendo": {JOY_BUTTON_A: "B", JOY_BUTTON_B: "A", JOY_BUTTON_X: "Y", JOY_BUTTON_Y: "X",
		JOY_BUTTON_LEFT_SHOULDER: "L", JOY_BUTTON_RIGHT_SHOULDER: "R", JOY_BUTTON_MAX: "ZR",
		JOY_BUTTON_BACK: "−", JOY_BUTTON_START: "+", JOY_BUTTON_RIGHT_STICK: "R-stick press"},
}

## Binds `action` to `keycode`; an action already on that key takes this
## one's old key (a swap). Returns false for a reserved key.
func bind_key(action: String, keycode: int) -> bool:
	if RESERVED_KEYS.has(keycode) or keycode == KEY_NONE:
		return false
	var old := key(action)
	for a in KEY_ACTIONS:
		if a[0] != action and key(a[0]) == keycode:
			keys[a[0]] = old
	keys[action] = keycode
	_save()
	changed.emit()
	return true

func reset_keys() -> void:
	keys = {}
	_save()
	changed.emit()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for bus in BUSES:
		if AudioServer.get_bus_index(bus) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, bus)
			AudioServer.set_bus_send(i, "Master")
	_load()
	apply()

func set_value(key: String, value) -> void:
	if get(key) == value:
		return
	set(key, value)
	apply()
	_save()
	changed.emit()

## The volume setting (0 to 1) of a bus: "Master", "SFX", "Music", "Ambience".
func volume(bus: String) -> float:
	match bus:
		"Master": return master_volume
		"SFX": return sfx_volume
		"Music": return music_volume
		"Ambience": return ambience_volume
	return 1.0

func apply() -> void:
	Engine.time_scale = speed
	Palette.colorblind = colorblind
	_apply_text_size()
	for bus in ["Master"] + BUSES:
		var i := AudioServer.get_bus_index(bus)
		if i >= 0:
			var v := volume(bus)
			AudioServer.set_bus_mute(i, v <= 0.0)
			AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.0001)))
	# headless has no window; under Movie Maker the window is the movie's frame
	# (tools/render_replay.sh sizes it), so the saved fullscreen never applies
	if DisplayServer.get_name() == "headless" or Engine.get_write_movie_path() != "":
		return
	# FRONTLINES_WINDOW=1280x800 (the Steam Deck's screen): a window that size,
	# whatever the saved fullscreen setting, to check layouts at another size
	var forced := OS.get_environment("FRONTLINES_WINDOW").split("x")
	if forced.size() == 2 and forced[0].is_valid_int() and forced[1].is_valid_int():
		var win_size := Vector2i(int(forced[0]), int(forced[1]))
		var w := get_window()
		if w.mode != Window.MODE_WINDOWED or w.size != win_size:
			w.mode = Window.MODE_WINDOWED
			w.size = win_size
			w.move_to_center()
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
		return
	var win := get_window()
	if fullscreen and win.mode != Window.MODE_FULLSCREEN:
		win.mode = Window.MODE_FULLSCREEN
	elif not fullscreen and win.mode == Window.MODE_FULLSCREEN:
		win.mode = Window.MODE_WINDOWED
		win.move_to_center()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)

## The font of the chosen text size, as the theme default (every Control's
## get_theme_default_font), then a theme refresh so open screens re-lay out.
func _apply_text_size() -> void:
	text_size = clampi(text_size, 0, TEXT_FONTS.size() - 1)
	if text_size == _font_applied:
		return
	var font := load(TEXT_FONTS[text_size]) as Font
	if font == null:
		return
	_font_applied = text_size
	PartCardUI.text_scaled(TEXT_SCALES[text_size])
	ThemeDB.fallback_font = font
	var project := ThemeDB.get_project_theme()
	if project != null:
		project.default_font = font
	ThemeDB.get_default_theme().default_font = font
	if is_inside_tree():
		get_tree().root.propagate_notification(Control.NOTIFICATION_THEME_CHANGED)

func _load() -> void:
	var cfg := ConfigFile.new()
	if OS.get_environment("SteamDeck") == "1" or OS.get_environment("FRONTLINES_DECK") == "1":
		text_size = 1 # the Deck's small screen (until the player picks one)
	if cfg.load(PATH) != OK:
		return
	text_size = int(cfg.get_value("display", "text_size", text_size))
	if OS.get_environment("FRONTLINES_TEXT_SIZE").is_valid_int(): # 0/1/2, for layout checks
		text_size = int(OS.get_environment("FRONTLINES_TEXT_SIZE"))
	speed = float(cfg.get_value("game", "speed", speed))
	if not SPEEDS.has(speed):
		speed = 1.0
	screen_shake = bool(cfg.get_value("game", "screen_shake", screen_shake))
	log_open = bool(cfg.get_value("game", "log_open", log_open))
	describe_on_shift = bool(cfg.get_value("game", "describe_on_shift", describe_on_shift))
	operator_tips = bool(cfg.get_value("game", "operator_tips", operator_tips))
	master_volume = clampf(float(cfg.get_value("audio", "master_volume", master_volume)), 0.0, 1.0)
	sfx_volume = clampf(float(cfg.get_value("audio", "sfx_volume", sfx_volume)), 0.0, 1.0)
	music_volume = clampf(float(cfg.get_value("audio", "music_volume", music_volume)), 0.0, 1.0)
	ambience_volume = clampf(float(cfg.get_value("audio", "ambience_volume", ambience_volume)), 0.0, 1.0)
	fullscreen = bool(cfg.get_value("display", "fullscreen", fullscreen))
	vsync = bool(cfg.get_value("display", "vsync", vsync))
	colorblind = bool(cfg.get_value("accessibility", "colorblind", colorblind))
	reduce_motion = bool(cfg.get_value("accessibility", "reduce_motion", reduce_motion))
	pad_cursor_speed = float(cfg.get_value("game", "pad_cursor_speed", pad_cursor_speed))
	if not PAD_SPEEDS.has(pad_cursor_speed):
		pad_cursor_speed = 1.0
	unlock_all_parts = bool(cfg.get_value("debug", "unlock_all_parts", false))
	reset_achievements = bool(cfg.get_value("debug", "reset_achievements", false)) or OS.get_environment("FRONTLINES_RESET_ACHIEVEMENTS") == "1"
	keys = {}
	for a in KEY_ACTIONS:
		if cfg.has_section_key("keys", a[0]):
			keys[a[0]] = int(cfg.get_value("keys", a[0]))

## The achievements reset is done: off again, in the file too.
func reset_achievements_done() -> void:
	reset_achievements = false
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK and cfg.has_section_key("debug", "reset_achievements"):
		cfg.erase_section_key("debug", "reset_achievements")
		cfg.save(PATH)

func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("game", "speed", speed)
	cfg.set_value("game", "screen_shake", screen_shake)
	cfg.set_value("game", "log_open", log_open)
	cfg.set_value("game", "describe_on_shift", describe_on_shift)
	cfg.set_value("game", "operator_tips", operator_tips)
	cfg.set_value("audio", "master_volume", master_volume)
	cfg.set_value("audio", "sfx_volume", sfx_volume)
	cfg.set_value("audio", "music_volume", music_volume)
	cfg.set_value("audio", "ambience_volume", ambience_volume)
	cfg.set_value("display", "fullscreen", fullscreen)
	cfg.set_value("display", "vsync", vsync)
	cfg.set_value("display", "text_size", text_size)
	cfg.set_value("accessibility", "colorblind", colorblind)
	cfg.set_value("accessibility", "reduce_motion", reduce_motion)
	cfg.set_value("game", "pad_cursor_speed", pad_cursor_speed)
	if unlock_all_parts:
		cfg.set_value("debug", "unlock_all_parts", true)
	for a in keys:
		cfg.set_value("keys", a, keys[a])
	cfg.save(PATH)
