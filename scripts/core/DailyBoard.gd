class_name DailyBoard
extends Node
## The Daily Operation's Steam leaderboards (Logan, 2026-11-08): one board
## per day's seed, named "daily_<date>" (the date Daily.setup seeds from, so
## pilots on the same date share a run and a board), highest score first,
## scored by Daily.score. Shows the top 10, the pilot's friends and the
## pilot's own rank. A child of SteamService (`SteamService.daily_board`);
## without Steam nothing posts and fetch() reports {"offline": true}.
##
## Steam answers through signals that don't say which request they answer,
## so requests run one at a time (_run), each with a timeout.
## A finished daily is posted when the debrief opens; one that couldn't be
## (offline, Steam down) is kept in Profile.daily ("posted": false) and
## posted at the next launch with Steam.

## A day's board, fetched: {date, top: [entry], friends: [entry],
## me: entry or {}, total: int, offline: bool, error: String}.
## An entry is {rank, score, name, steam_id, me: bool}.
signal fetched(board: Dictionary)
## The pilot's score went up (or not): {date, ok, score, rank, changed}.
signal posted(result: Dictionary)

const SORT_DESCENDING := 2   # k_ELeaderboardSortMethodDescending
const DISPLAY_NUMERIC := 1   # k_ELeaderboardDisplayTypeNumeric
const REQUEST_GLOBAL := 0
const REQUEST_AROUND_USER := 1
const REQUEST_FRIENDS := 2
const TOP := 10
const TIMEOUT := 10.0
const NAME_WAIT := 3.0

var _busy: bool = false
var _queue: Array[Callable] = []
var _handles: Dictionary = {} # date -> leaderboard handle
## The last board fetched for each date (shown at once while a fresh one loads).
var cache: Dictionary = {}

static func board_name(date: String) -> String:
	return "daily_" + date

## Posts the finished daily in Profile.daily if it hasn't been yet.
func submit_pending() -> void:
	var d: Dictionary = Profile.daily
	if SteamService.api() == null or str(d.get("result", "")) == "" or d.get("posted", true):
		return
	var date := str(d.get("date", ""))
	var score := int(d.get("score", 0))
	_enqueue(func(): await _post(date, score))

## Fetches a day's board; `fetched` carries it.
func fetch(date: String) -> void:
	if SteamService.api() == null:
		fetched.emit({"date": date, "offline": true, "top": [], "friends": [], "me": {}, "total": 0, "error": ""})
		return
	_enqueue(func(): await _fetch(date))

func _enqueue(job: Callable) -> void:
	_queue.append(job)
	if not _busy:
		_run()

func _run() -> void:
	_busy = true
	while not _queue.is_empty():
		var job: Callable = _queue.pop_front()
		await job.call()
	_busy = false

## Waits for `sig` (or `timeout` seconds) and returns its arguments, or null.
func _wait(sig: Signal, timeout: float = TIMEOUT) -> Variant:
	var box := {"args": null}
	var cb := func(...args): box["args"] = args
	sig.connect(cb)
	var t := 0.0
	while box["args"] == null and t < timeout:
		await get_tree().process_frame
		t += get_process_delta_time()
	sig.disconnect(cb)
	return box["args"]

## The day's board handle (made the first time anyone posts or looks), or 0.
func _handle(date: String) -> int:
	if _handles.has(date):
		return _handles[date]
	var steam := SteamService.api()
	if steam == null:
		return 0
	steam.findOrCreateLeaderboard(board_name(date), SORT_DESCENDING, DISPLAY_NUMERIC)
	var r = await _wait(steam.leaderboard_find_result)
	if r == null or not r[1] or int(r[0]) == 0:
		push_warning("Steam: daily board %s not found" % board_name(date))
		return 0
	_handles[date] = int(r[0])
	return _handles[date]

func _post(date: String, score: int) -> void:
	var h: int = await _handle(date)
	var steam := SteamService.api()
	var result := {"date": date, "ok": false, "score": score, "rank": 0, "changed": false}
	if h != 0 and steam != null:
		steam.uploadLeaderboardScore(score, true, PackedInt32Array(), h)
		var r = await _wait(steam.leaderboard_score_uploaded)
		if r != null and r[0]:
			var info: Dictionary = r[2] if r[2] is Dictionary else {}
			result["ok"] = true
			result["rank"] = int(info.get("new_rank", 0))
			result["changed"] = bool(info.get("score_changed", false))
	if result["ok"] and str(Profile.daily.get("date", "")) == date:
		Profile.daily["posted"] = true
		Profile.save()
	CrashLog.crumb("Daily board %s: post %d %s" % [date, score, "ok, rank %d" % result["rank"] if result["ok"] else "failed"])
	posted.emit(result)

func _fetch(date: String) -> void:
	var board := {"date": date, "offline": false, "top": [], "friends": [], "me": {}, "total": 0, "error": ""}
	var h: int = await _handle(date)
	var steam := SteamService.api()
	if h == 0 or steam == null:
		board["error"] = "Couldn't reach the Steam leaderboard."
		fetched.emit(board)
		return
	board["total"] = int(steam.getLeaderboardEntryCount(h))
	board["top"] = await _download(h, REQUEST_GLOBAL, 1, TOP)
	board["friends"] = await _download(h, REQUEST_FRIENDS, 0, 0)
	var around: Array = await _download(h, REQUEST_AROUND_USER, 0, 0)
	for e in around:
		if e["me"]:
			board["me"] = e
	await _fill_names(board)
	cache[date] = board
	fetched.emit(board)

func _download(h: int, kind: int, start: int, end: int) -> Array:
	var steam := SteamService.api()
	if steam == null:
		return []
	steam.downloadLeaderboardEntries(start, end, kind, h)
	var r = await _wait(steam.leaderboard_scores_downloaded)
	if r == null or not (r[2] is Array):
		return []
	var out: Array = []
	for e in r[2]:
		var id := int(e.get("steam_id", 0))
		out.append({"rank": int(e.get("global_rank", 0)), "score": int(e.get("score", 0)),
			"steam_id": id, "name": "", "me": id == SteamService.user_id})
	return out

## Names for every entry: Steam knows friends' at once; anyone else's is
## asked for and waited on a moment (they show as "Pilot" if it doesn't come).
func _fill_names(board: Dictionary) -> void:
	var steam := SteamService.api()
	var entries: Array = board["top"] + board["friends"] + ([board["me"]] if not board["me"].is_empty() else [])
	var asked := false
	for e in entries:
		if not e["me"] and steam.requestUserInformation(e["steam_id"], true):
			asked = true
	if asked:
		await _wait(steam.persona_state_change, NAME_WAIT) # most arrive together
		await get_tree().create_timer(0.3).timeout
	for e in entries:
		var n: String = SteamService.user_name if e["me"] else str(steam.getFriendPersonaName(e["steam_id"]))
		e["name"] = "Pilot" if n == "" or n == "[unknown]" else n
