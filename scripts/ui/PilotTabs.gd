class_name PilotTabs
extends HBoxContainer
## Co-op (Logan, 2026-12-11; proposal, to be seen): one tab per pilot above
## your mech's health bar, in their color: their name, their HP, a tick once
## they've ended their turn, "down" when their mech is. Click one to see
## their mech as if it were yours (parts, HP, statuses, cards, Heat; their
## cards can't be played); your own tab brings you back. On a pad, the
## D-pad's left/right when no card is picked.

signal picked(seat: int)

const H := 26.0

var _buttons: Array[Button] = []
var _names: Array = []
var _me: int = 0

func setup(names: Array, me: int) -> void:
	_names = names
	_me = me
	add_theme_constant_override("separation", 4)
	for c in get_children():
		c.queue_free()
	_buttons.clear()
	for i in range(names.size()):
		var b := GlassPanel.button("", 12, false, Palette.pilot_color(i))
		b.custom_minimum_size = Vector2(0, H)
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(func(): picked.emit(i))
		add_child(b)
		_buttons.append(b)

## `view`: the seat shown; `done`: ended their turn; `hp`: 0..1; `down`: mech defeated.
func refresh(view: int, done: Array, hp: Array, down: Array) -> void:
	for i in range(_buttons.size()):
		var b := _buttons[i]
		var name := str(_names[i]) + (" (you)" if i == _me else "")
		var tag := "  down" if down[i] else ("  ✓" if done[i] else "")
		b.text = "%s  %d%%%s" % [name, roundi(float(hp[i]) * 100.0), tag]
		b.button_pressed = i == view
		b.modulate = Color(1, 1, 1, 1.0 if i == view else 0.72)
		b.tooltip_text = "Your mech" if i == _me else "See %s's mech (their cards can't be played from here)" % _names[i]
