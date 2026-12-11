class_name SupportPicker
extends Control
## Co-op support play (Logan, 2026-12-11): right-click a card that can help
## a partner (CardData.can_support) and the other pilots' names open above
## it; pick one and their mech opens in the middle of the screen as a holo
## glass panel; click one of its parts to play the card there. Esc, a right
## click or Cancel closes it. On a pad: X on the card, the D-pad picks.

signal chosen(seat: int, part: ComponentData)
signal closed()

var _list: VBoxContainer
var _panel: PanelContainer
var _grid: ChassisGridUI
var _seat: int = -1

## `pilots`: [{seat, name, mech}] (living partners), over `card_rect` (global).
func open_list(card: CardData, pilots: Array, card_rect: Rect2) -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 360
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", GlassPanel.panel_style(GlassPanel.HOLO, 8.0))
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 4)
	box.add_child(_list)
	_list.add_child(UIKit.label("%s on…" % card.name, 13, Palette.TEXT_MUTED))
	for p in pilots:
		var b := GlassPanel.button(str(p["name"]), 14, false, Palette.pilot_color(int(p["seat"])))
		b.custom_minimum_size = Vector2(160, 32)
		b.pressed.connect(func(): _open_mech(card, int(p["seat"]), str(p["name"]), p["mech"]))
		_list.add_child(b)
	var cancel := GlassPanel.button("Cancel", 12)
	cancel.pressed.connect(close)
	_list.add_child(cancel)
	add_child(box)
	await get_tree().process_frame
	if not is_instance_valid(box):
		return
	box.global_position = Vector2(card_rect.get_center().x - box.size.x / 2.0, card_rect.position.y - box.size.y - 8.0)
	box.global_position.x = clampf(box.global_position.x, 8.0, get_viewport_rect().size.x - box.size.x - 8.0)
	box.global_position.y = maxf(8.0, box.global_position.y)
	if _list.get_child_count() > 1:
		(_list.get_child(1) as Button).grab_focus()

func _open_mech(card: CardData, seat: int, pilot_name: String, mech: MechData) -> void:
	_seat = seat
	if _panel != null:
		_panel.queue_free()
	_panel = PanelContainer.new()
	var style := GlassPanel.panel_style(Palette.pilot_color(seat), 14.0)
	if style is StyleBoxFlat:
		style.bg_color.a = maxf(style.bg_color.a, 0.92) # the mech under it shouldn't show through
	_panel.add_theme_stylebox_override("panel", style)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_panel.add_child(v)
	var title := UIKit.label("%s  ·  %s" % [pilot_name.to_upper(), mech.name], 16, Palette.pilot_color(seat))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var hint := UIKit.label("Pick the part for %s." % card.name, 13, Palette.TEXT_MUTED)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(hint)
	_grid = ChassisGridUI.new()
	_grid.setup(mech, 40.0)
	_grid.custom_minimum_size = _grid.size
	_grid.spotlight = true # fully shown: it's what's being picked from
	var center := CenterContainer.new()
	center.add_child(_grid)
	v.add_child(center)
	var cancel := GlassPanel.button("Cancel", 12)
	cancel.pressed.connect(close)
	v.add_child(cancel)
	add_child(_panel)
	await get_tree().process_frame
	if is_instance_valid(_panel):
		_panel.position = (get_viewport_rect().size - _panel.size) / 2.0

func close() -> void:
	closed.emit()
	queue_free()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		close()
		accept_event()

## A click on one of the partner's living parts plays the card there.
func _input(event: InputEvent) -> void:
	if _grid == null or not is_instance_valid(_grid):
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var cell := _grid.cell_at(event.global_position)
		if cell != null and cell.component != null and not cell.component.destroyed:
			get_viewport().set_input_as_handled()
			chosen.emit(_seat, cell.component)
			close()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()
