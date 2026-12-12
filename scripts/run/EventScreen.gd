extends RunScreen
## An event stop (data/events.json, Claude's drafts for Logan to vet): the
## event's text and its choices; picking one shows what happened, then
## Continue moves on (or, for a choice that leads on, what happened so far
## and then the next step's text and choices). The event was picked when
## the stop was entered and is saved, so leaving and continuing shows the
## same one.

const PANEL_W := 620.0

var _content: VBoxContainer
var _title: Label
var _text: Label
var _choices: VBoxContainer
var _result: Label
var _continue: Button
var _backdrop: Texture2D = null
## Co-op: each choice's button by index, the pilots' votes on it (seat ->
## index), and whether the roll between split votes is playing.
var _buttons: Dictionary = {}
var _votes: Dictionary = {}
var _rolling := false

func screen_phase() -> String:
	return RunData.PHASE_EVENT

func screen_title() -> String:
	return "Event"

## Co-op: the team votes on the choice, then each pilot readies up.
func coop_mode() -> String:
	return "event"

## The event's own scene (assets/events/<event id>.png), dimmed under the text.
func backdrop() -> Texture2D:
	return _backdrop

func _build() -> void:
	var path := "res://assets/events/%s.png" % run.event.get("id", "")
	_backdrop = load(path) if ResourceLoader.exists(path) else null
	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", 16)
	add_child(_content)
	_content.add_child(UIKit.label("EVENT", 12, Palette.LINK))
	_title = UIKit.label("", 28)
	_content.add_child(_title)
	_text = UIKit.label("", 16, Color("aab2c3"), true)
	_content.add_child(_text)
	_result = UIKit.label("", 16, Palette.TEXT, true)
	_content.add_child(_result)
	_choices = VBoxContainer.new()
	_choices.add_theme_constant_override("separation", 10)
	_content.add_child(_choices)
	var row := HBoxContainer.new()
	row.add_child(UIKit.spacer())
	_continue = UIKit.button("Continue", Palette.HARDPOINT, Vector2(170, 46))
	_continue.pressed.connect(_on_continue)
	row.add_child(_continue)
	_content.add_child(row)
	_refresh()
	_coop_hooks.call_deferred() # once RunScreen has put the co-op layer on

func _coop_hooks() -> void:
	if coop == null:
		return
	coop.sync.vote_settled.connect(_on_vote_settled)
	coop.sync.applied.connect(_on_coop_applied)
	_votes = coop.sync.votes.get("event", {}).duplicate()
	_refresh()

## The step's choices (an event with steps rebuilds them as it goes on).
func _build_choices() -> void:
	for c in _choices.get_children():
		c.queue_free()
	_buttons.clear()
	for v in RunEvents.visible_choices(run):
		# the choice and what it costs, now or in the next fight (EventOutcome)
		var b := UIKit.button(EventOutcome.button_text(v["choice"], RunEvents.has_alert(run)), Color.TRANSPARENT, Vector2(PANEL_W, 48), 16)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		for state in ["normal", "hover", "pressed", "disabled"]:
			var st: StyleBoxFlat = b.get_theme_stylebox(state).duplicate()
			st.content_margin_left = 16
			b.add_theme_stylebox_override(state, st)
		if not RunEvents.affordable(run, v["choice"]):
			b.disabled = true
			b.text += "  ·  not enough scraps"
		b.pressed.connect(_choose.bind(v["index"]))
		_choices.add_child(b)
		_buttons[int(v["index"])] = b
		if coop != null:
			_tag_votes(b, int(v["index"]))

## Co-op: who voted for this choice, a name in their color at its right end.
func _tag_votes(b: Button, index: int) -> void:
	var seats := _votes.keys().filter(func(k): return int(_votes[k]) == index)
	if seats.is_empty():
		return
	seats.sort()
	var tags := HBoxContainer.new()
	tags.add_theme_constant_override("separation", 6)
	tags.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tags.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	tags.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tags.position.x -= 12
	for k in seats:
		var l := UIKit.label("● " + coop.sync.pilot_name(int(k)), 12, Palette.pilot_color(int(k)))
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tags.add_child(l)
	b.add_child(tags)

func _layout(screen: Vector2) -> void:
	_content.position = Vector2((screen.x - PANEL_W) / 2.0, TOP_BAR_H + 60.0)
	_content.size = Vector2(PANEL_W, 0)

func _refresh() -> void:
	var def := RunEvents.current(run)
	var done: bool = run.event.get("resolved", false) or RunEvents.event_def(run).is_empty()
	_title.text = def.get("title", "Nothing here")
	_text.text = def.get("text", "") if not done else RunEvents.event_def(run).get("text", "")
	_result.text = run.event.get("result", "")
	_result.visible = _result.text != ""
	# mid-event, what happened so far reads before the next step's text
	var stepping: bool = not done and str(run.event.get("step", "")) != ""
	_content.move_child(_result, 2 if stepping else 3)
	_build_choices()
	_choices.visible = not done
	_continue.visible = done
	if coop != null:
		coop.mode = "ready" if done else "event"
		coop.refresh()
		var mine := coop.sync.voted("event")
		for i in _buttons:
			if mine or _rolling:
				_buttons[i].disabled = true
		if done and coop.is_ready():
			_continue.disabled = true
			_continue.text = "Ready"
	refresh_header()

func _choose(i: int) -> void:
	if coop != null: # the team's choice: a vote (GroupVote), settled once everyone has
		if _rolling or coop.sync.voted("event"):
			return
		Audio.play("prime")
		coop.sync.vote("event", i)
		return
	run.resolve_event(i)
	SaveGame.save(run)
	_refresh()

func _on_continue() -> void:
	if SceneRouter.is_busy():
		return
	if coop != null:
		coop.ready_up()
		_refresh()
		return
	run.finish_event()
	RunState.advance()

func _on_coop_applied(_n: int, _seat: int, cmd: Dictionary) -> void:
	if _rolling or str(cmd.get("type", "")) != "vote":
		return
	_votes = coop.sync.votes.get("event", {}).duplicate()
	_refresh()

## The team's choice is in (and has played out on the run): split votes roll
## between the choices picked, bouncing like the deployment orders' gamble;
## then what happened shows.
func _on_vote_settled(r: Dictionary) -> void:
	if str(r.get("kind", "")) != "event":
		return
	_votes = r.get("picks", {}).duplicate()
	if r.get("rolled", false) and not GameSettings.reduce_motion and r.get("choice") != null:
		_rolling = true
		var options: Array = r["options"]
		var n := options.size()
		var steps := n * 3 + options.find(r["choice"]) + 1
		var wait := 0.06
		for i in range(steps):
			_light(int(options[i % n]))
			Audio.play("holo", 0.05, -6.0)
			await get_tree().create_timer(wait).timeout
			wait *= 1.13
		_light(int(r["choice"]))
		Audio.play("reel_land", 0.03)
		await get_tree().create_timer(0.9).timeout
		_rolling = false
	_votes = {}
	_refresh()

func _light(index: int) -> void:
	for i in _buttons:
		if is_instance_valid(_buttons[i]):
			_buttons[i].modulate = Color(1.5, 1.35, 0.7) if i == index else Color(1, 1, 1, 0.55)
