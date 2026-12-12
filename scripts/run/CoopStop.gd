class_name CoopStop
extends Control
## Co-op on the run screens (Frontlines Co-op, Phase 21.8): what every
## between-fight screen needs while the run is a session's (CoopSession).
##
## - A strip of pilots along the bottom, in their colors: who's still
##   working at this stop and who's Ready (or, on the map and at an event,
##   who has voted).
## - Moving on together: once the team's run has moved (every pilot Ready,
##   a vote settled), `moved` is emitted; by default the screen goes on
##   (RunState.advance). A screen that plays something first (the vote
##   roll) takes `moved` itself with `on_move`.
## - Brought back in step by the host (a resync): the run is rebuilt, so the
##   screen is too. A dropped pilot: "Waiting for <name> to reconnect…",
##   with the host's Release / Save and quit. The session ending: back to
##   the War Room (the host's save keeps the run).
## Solo screens never make one (attach returns null).

signal moved()

const STRIP_H := 30.0

var sync: CoopSync
## What the screen goes on with once the team's run has moved (default: RunState.advance).
var on_move: Callable
## "ready", or the vote kind shown ("node", "event").
var mode := "ready"
var _key := ""
## The picks of the vote that just settled (still shown as voted while its
## roll plays), cleared when the next vote opens.
var _settled: Dictionary = {}
var _strip: HBoxContainer
var _note: Label
var _wait_box: PanelContainer
var _gone := false

## The session's sync while this is a co-op run, else null.
static func session() -> CoopSync:
	return CoopSession.sync if CoopSession.in_run() else null

## Puts the co-op layer on `screen` (null when the run isn't a session's).
static func attach(screen: Control, p_mode: String = "ready") -> CoopStop:
	var s := session()
	if s == null:
		return null
	var c := CoopStop.new()
	c.sync = s
	c.mode = p_mode
	c.z_index = 250
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(c)
	return c

## Where the team's run is: a change means it has moved on.
static func position_key(run: RunData) -> String:
	return "%s|%d|%d|%d" % [run.phase, run.current_node_id, run.path.size(), run.map.get_instance_id()]

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_key = position_key(sync.run)
	_strip = HBoxContainer.new()
	_strip.add_theme_constant_override("separation", 6)
	_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_strip)
	_note = UIKit.label("", 12, Palette.TEXT_MUTED)
	_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_note)
	sync.applied.connect(_on_applied)
	sync.vote_settled.connect(_on_vote_settled)
	sync.resynced.connect(_on_resynced)
	sync.paused_for.connect(_on_paused)
	sync.resumed.connect(_on_resumed)
	sync.ended.connect(_on_ended)
	get_viewport().size_changed.connect(_place)
	refresh()
	if sync.paused and not sync.missing.is_empty():
		_on_paused(int(sync.missing[0]))
	# a command that came in while the screen was still fading in
	_check_moved.call_deferred()

func _exit_tree() -> void:
	_gone = true
	for pair in [[sync.applied, _on_applied], [sync.vote_settled, _on_vote_settled], [sync.resynced, _on_resynced], [sync.paused_for, _on_paused],
			[sync.resumed, _on_resumed], [sync.ended, _on_ended]]:
		if (pair[0] as Signal).is_connected(pair[1]):
			(pair[0] as Signal).disconnect(pair[1])

## This pilot is done here: their part of the stop, then Ready to the team.
func ready_up() -> void:
	if not is_ready():
		_sent_ready = true
		sync.ready_up()
		refresh()

func is_ready(seat: int = -1) -> bool:
	var k := sync.my_seat if seat < 0 else seat
	return sync.run.pilot_ready(k) or (k == sync.my_seat and _sent_ready)

var _sent_ready := false

## Marks this pilot's Ready as sent (it shows at once, before the host's echo).
func mark_sent() -> void:
	_sent_ready = true
	refresh()

func voted(seat: int) -> bool:
	return sync.voted(mode, seat) or (str(_settled.get("kind", "")) == mode and _settled.get("picks", {}).has(seat))

func _on_vote_settled(r: Dictionary) -> void:
	_settled = r

## Who's still to move at this stop (names), for "Waiting for …".
func waiting_for() -> Array:
	var out := []
	for k in range(sync.run.pilot_count()):
		if sync.gone.has(k):
			continue
		var done := voted(k) if mode != "ready" else is_ready(k)
		if not done:
			out.append(sync.pilot_name(k))
	return out

func refresh() -> void:
	if _strip == null:
		return
	for c in _strip.get_children():
		_strip.remove_child(c) # now, so the strip measures only the new chips
		c.queue_free()
	for k in range(sync.run.pilot_count()):
		var col := Palette.pilot_color(k)
		var state := ""
		var done := false
		if sync.gone.has(k):
			state = "left"
		elif mode == "ready":
			done = is_ready(k)
			state = "Ready" if done else ("orders" if sync.run.pilot_orders_pending(k) else "working")
		elif mode == "node" and sync.run.pilot_orders_pending(k) and not voted(k):
			state = "refit" if sync.run.pilot(k).orders.get("opening_refit", false) else "orders"
		else:
			done = voted(k)
			state = "voted" if done else "choosing"
		var chip := PanelContainer.new()
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var st := GlassPanel.panel_style(col, 6.0)
		st.bg_color = Color(col.darkened(0.75), 0.82 if done else 0.55)
		st.border_color = Color(col, 0.95 if done else 0.45)
		st.content_margin_left = 10
		st.content_margin_right = 10
		st.content_margin_top = 3
		st.content_margin_bottom = 3
		chip.add_theme_stylebox_override("panel", st)
		var name := sync.pilot_name(k) + (" (you)" if k == sync.my_seat else "")
		var l := UIKit.label("%s  ·  %s%s" % [name, state, "  ✓" if done else ""], 12, col if done else Color(col, 0.75))
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_child(l)
		_strip.add_child(chip)
	var waiting := waiting_for()
	var mine_done := (voted(sync.my_seat) if mode != "ready" else is_ready())
	_note.text = ("Waiting for " + ", ".join(waiting)) if mine_done and not waiting.is_empty() else ""
	_place.call_deferred()

func _place() -> void:
	if _strip == null or not is_inside_tree():
		return
	var screen := get_viewport_rect().size
	_strip.reset_size()
	var bottom := screen.y - 10.0
	var above: Control = get_parent().coop_strip_above() if get_parent().has_method("coop_strip_above") else null
	if above != null and is_instance_valid(above): # a footer with the screen's own buttons
		bottom = above.get_global_rect().position.y - 8.0
	_strip.position = Vector2(round((screen.x - _strip.size.x) / 2.0), bottom - STRIP_H)
	_note.reset_size()
	_note.position = Vector2(round((screen.x - _note.size.x) / 2.0), _strip.position.y - 20.0)
	if _wait_box != null:
		_wait_box.reset_size()
		_wait_box.position = Vector2(round((screen.x - _wait_box.size.x) / 2.0), screen.y * 0.3)

func _on_applied(_n: int, _seat: int, cmd: Dictionary) -> void:
	if str(cmd.get("type", "")) == "vote" and sync.votes.has(str(cmd.get("kind", ""))):
		_settled = {} # a new vote has opened
	refresh()
	_check_moved()

func _check_moved() -> void:
	if _gone or sync.run == null:
		return
	if sync.run.is_over() or position_key(sync.run) != _key:
		_key = position_key(sync.run) if not sync.run.is_over() else "over"
		moved.emit()
		if on_move.is_valid():
			on_move.call()
		else:
			go_on()

## Whether the screen is on its way out (the team moved, a resync, the end).
func moving() -> bool:
	return _gone

## Dims and blocks the screen under the top bar once this pilot is Ready
## (what they did here has gone to the team; nothing more to change).
func lock(top: float = TopBar.HEIGHT) -> void:
	var b := ColorRect.new()
	b.color = Color(0, 0, 0, 0.5)
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.set_anchors_preset(Control.PRESET_FULL_RECT)
	b.offset_top = top
	add_child(b)
	move_child(b, 0)

## Goes to wherever the team's run is now.
func go_on() -> void:
	if _gone:
		return
	_gone = true
	RunState.run = sync.run
	RunState.advance()

func _on_resynced(_n: int) -> void:
	RunState.run = sync.run
	_gone = true
	RunState.advance()

func _on_ended(_why: String) -> void:
	if _gone:
		return
	_gone = true
	if sync.run != null and sync.run.is_over():
		RunState.advance()
		return
	SceneRouter.go(SceneRouter.WAR_ROOM)

func _on_paused(seat: int) -> void:
	if _wait_box != null:
		_wait_box.queue_free()
	_wait_box = PanelContainer.new()
	_wait_box.add_theme_stylebox_override("panel", GlassPanel.panel_style(Palette.WARNING, 14.0))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	_wait_box.add_child(v)
	var t := UIKit.label("WAITING FOR %s TO RECONNECT…" % sync.pilot_name(seat).to_upper(), 18, Palette.WARNING)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var l := UIKit.label("The team waits until they're back.", 13, Palette.TEXT_MUTED)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l)
	if sync.is_host():
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 8)
		var rel := GlassPanel.button("Go on without %s" % sync.pilot_name(seat), 13, false, Palette.WARNING)
		rel.pressed.connect(func(): sync.release(seat))
		row.add_child(rel)
		var quit := GlassPanel.button("Save and quit", 13)
		quit.pressed.connect(func(): sync.save_and_quit())
		row.add_child(quit)
		v.add_child(row)
	add_child(_wait_box)
	_place.call_deferred()

func _on_resumed() -> void:
	if _wait_box != null:
		_wait_box.queue_free()
		_wait_box = null
	refresh()

## The settings menu's Eject, in co-op: this pilot leaves the session (the
## host can release them or wait); the run goes on without ending.
static func leave_session() -> void:
	CoopSession.leave()
	SceneRouter.go(SceneRouter.WAR_ROOM)
