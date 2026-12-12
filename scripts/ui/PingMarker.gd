class_name PingMarker
extends Control
## Co-op ping (CoopSync.ping): a pulsing ring in the pilot's color with
## their name, over what they pointed at (an enemy part, a map stop),
## following it while it moves, gone after a few seconds. One per pilot: a
## new ping from the same pilot replaces their last.

const LIFE := 4.0
const R := 26.0

var _at: Callable # -> Vector2 (global), or Vector2.INF once the thing is gone
var _color: Color
var _name: String
var _t := 0.0

## Puts a ping on `host` (replacing `seat`'s last there).
static func show_on(host: Node, seat: int, who: String, at: Callable) -> PingMarker:
	var old := host.get_node_or_null("Ping%d" % seat)
	if old != null:
		old.name = "PingOld%d" % seat
		old.queue_free()
	var p := PingMarker.new()
	p.name = "Ping%d" % seat
	p._at = at
	p._color = Palette.pilot_color(seat)
	p._name = who
	p.z_index = 300
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.top_level = true
	host.add_child(p)
	Audio.play("holo", 0.04, -2.0)
	return p

func _process(delta: float) -> void:
	_t += delta
	if _t >= LIFE:
		queue_free()
		return
	var g: Vector2 = _at.call() if _at.is_valid() else Vector2.INF
	if g == Vector2.INF:
		queue_free()
		return
	global_position = g
	queue_redraw()

func _draw() -> void:
	var fade := clampf((LIFE - _t) / 0.6, 0.0, 1.0)
	var pulse := 0.0 if GameSettings.reduce_motion else fmod(_t * 1.6, 1.0)
	draw_arc(Vector2.ZERO, R, 0.0, TAU, 40, Color(_color, 0.9 * fade), 3.0, true)
	if pulse > 0.0:
		draw_arc(Vector2.ZERO, R + pulse * 22.0, 0.0, TAU, 40, Color(_color, 0.6 * (1.0 - pulse) * fade), 2.0, true)
	# a little flag above it with the pilot's name
	var font := get_theme_default_font()
	var w := font.get_string_size(_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 14.0
	var box := Rect2(Vector2(-w / 2.0, -R - 26.0), Vector2(w, 18.0))
	draw_rect(box, Color(0.02, 0.04, 0.06, 0.85 * fade), true)
	draw_rect(box, Color(_color, fade), false, 1.0)
	draw_string(font, box.position + Vector2(7, 13), _name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(_color, fade))
	draw_line(Vector2(0, -R - 8.0), Vector2(0, -R), Color(_color, fade), 1.5)
