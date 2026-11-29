class_name DailyBoardView
extends GlassPanel
## A day's Daily Operation leaderboard (DailyBoard) on holo glass: Top 10 or
## Friends, and the pilot's own rank. Beside the Daily Operation pop-up
## (LocationPopup.open_daily). Shows the last board fetched at once, then
## the fresh one; without Steam it says so.

const W := 300.0
const PAD := 16.0
const ROW_H := 20.0

var _date: String = ""
var _friends: bool = false
var _board: Dictionary = {}
var _vbox: VBoxContainer
var _title: Label
var _tab_top: Button
var _tab_friends: Button
var _rows: VBoxContainer
var _me: Label
var _note: Label

func _ready() -> void:
	super() # clicks on it don't close the pop-up
	tint = 0.9
	size = Vector2(W, 200)
	_vbox = VBoxContainer.new()
	_vbox.position = Vector2(PAD, PAD - 4.0)
	_vbox.custom_minimum_size = Vector2(W - PAD * 2.0, 0)
	_vbox.add_theme_constant_override("separation", 6)
	add_child(_vbox)
	_title = UIKit.label("TODAY'S LEADERBOARD", 10, Palette.LINK)
	_vbox.add_child(_title)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	_vbox.add_child(tabs)
	_tab_top = GlassPanel.button("Top 10", 12, true)
	_tab_top.custom_minimum_size = Vector2(90, 28)
	_tab_top.pressed.connect(_set_tab.bind(false))
	tabs.add_child(_tab_top)
	_tab_friends = GlassPanel.button("Friends", 12)
	_tab_friends.custom_minimum_size = Vector2(90, 28)
	_tab_friends.pressed.connect(_set_tab.bind(true))
	tabs.add_child(_tab_friends)
	var rule := ColorRect.new()
	rule.color = Color(GlassPanel.HOLO, 0.35)
	rule.custom_minimum_size = Vector2(0, 1)
	_vbox.add_child(rule)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 2)
	_vbox.add_child(_rows)
	_note = UIKit.label("", 12, Color("9fb9b6"), true)
	_vbox.add_child(_note)
	_me = UIKit.label("", 13, Palette.LINK, true)
	_vbox.add_child(_me)
	SteamService.daily_board.fetched.connect(_on_fetched)
	SteamService.daily_board.posted.connect(_on_posted)

## Shows `date`'s board (cached first) and fetches it fresh.
func show_date(date: String) -> void:
	_date = date
	_title.text = "LEADERBOARD  ·  %s" % date
	_board = SteamService.daily_board.cache.get(date, {})
	if _board.is_empty():
		_note.text = "Loading..."
	_draw_board()
	refresh()

func refresh() -> void:
	if _date != "":
		SteamService.daily_board.fetch(_date)

func _on_posted(r: Dictionary) -> void:
	if r["date"] == _date:
		refresh()

func _on_fetched(board: Dictionary) -> void:
	if board["date"] != _date:
		return
	_board = board
	_draw_board()

func _set_tab(friends: bool) -> void:
	_friends = friends
	GlassPanel.style_button(_tab_top, not friends)
	GlassPanel.style_button(_tab_friends, friends)
	_draw_board()

func _draw_board() -> void:
	for c in _rows.get_children():
		c.queue_free()
	_me.text = ""
	if _board.get("offline", false):
		_note.text = "Leaderboards need Steam. Your score is kept and posts the next time you play with Steam running."
	elif str(_board.get("error", "")) != "":
		_note.text = str(_board["error"])
	elif not _board.is_empty():
		var list: Array = _board["friends"] if _friends else _board["top"]
		_note.text = "" if not list.is_empty() else ("No friends on today's board yet." if _friends else "No scores yet. Be the first.")
		for e in list.slice(0, DailyBoard.TOP if not _friends else 50):
			_rows.add_child(_row(e))
		var me: Dictionary = _board.get("me", {})
		if not me.is_empty():
			var of_friends := ""
			var fl: Array = _board["friends"]
			for i in fl.size():
				if fl[i]["me"] and fl.size() > 1:
					of_friends = "  ·  %s of %d friends" % [_ordinal(i + 1), fl.size()]
			_me.text = "You: #%d of %d  ·  %d%s" % [int(me["rank"]), int(_board["total"]), int(me["score"]), of_friends]
		elif not Profile.daily_played_today():
			_me.text = "Launch today's daily to get on the board."
	_resize()

func _row(e: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.custom_minimum_size = Vector2(W - PAD * 2.0, ROW_H)
	var col := Palette.LINK if e["me"] else Color("dffcf8")
	var rank := UIKit.label("#%d" % int(e["rank"]), 12, Color("9fb9b6") if not e["me"] else col)
	rank.custom_minimum_size = Vector2(44, 0)
	row.add_child(rank)
	var who := UIKit.label(str(e["name"]), 12, col)
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	who.clip_text = true
	who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(who)
	var score := UIKit.label(str(int(e["score"])), 12, col)
	score.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	score.custom_minimum_size = Vector2(56, 0)
	row.add_child(score)
	return row

static func _ordinal(n: int) -> String:
	var suffix := "th"
	if n % 100 < 11 or n % 100 > 13:
		suffix = {1: "st", 2: "nd", 3: "rd"}.get(n % 10, "th")
	return "%d%s" % [n, suffix]

## As tall as what's on it, at least `min_h` (the pop-up beside it).
var min_h: float = 0.0

func _resize() -> void:
	await get_tree().process_frame
	_vbox.size = Vector2(W - PAD * 2.0, 0)
	var h := maxf(min_h, _vbox.get_combined_minimum_size().y + PAD * 2.0 - 4.0)
	size = Vector2(W, h)
	queue_redraw()
