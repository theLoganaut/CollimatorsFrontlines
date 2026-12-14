class_name CoopSync
extends RefCounted
## Keeps a co-op run the same on every machine (Frontlines Co-op, Phase 21.5):
## lockstep over a CoopTransport.
##
## - Pilots send commands to the host; the host numbers them and sends each
##   one to everyone, itself included, so every machine runs the same
##   commands in the same order. A command is a fight command (CombatManager
##   apply: play, vent, end_turn) or a run one: "vote" (where to go, an
##   event choice: GroupVote once every pilot has voted), "ready" (done at a
##   stop, with the pilot's state: what they did at it on their own screen),
##   "state" (a pilot's state after their deployment orders), "release" (the
##   host lets a dropped pilot go).
## - Fights are built from the run on every machine as the team reaches one
##   (CoopFight), so only commands cross the wire.
## - After every command each guest sends a hash of its state; the host
##   compares it with its own. A guest out of step gets the last checkpoint
##   (the run between fights) and the commands since, rebuilds from them
##   and writes a desync report.
## - A pilot who drops pauses everyone ("Waiting for <name> to reconnect…");
##   they come back with the same key (their Steam id) and are brought up to
##   date the same way. The host can release them or save and quit.
## Pilots are known by `key` (their Steam id, or a name locally): transport
## ids can change when someone reconnects.

signal started()
## A command was run (every machine, in the same order).
signal applied(n: int, seat: int, cmd: Dictionary)
signal fight_started(fight: CombatManager)
signal fight_over(result: CombatManager.Result)
## The last vote was settled (GroupVote result, with "kind").
signal vote_settled(result: Dictionary)
## Waiting for a dropped pilot / everyone's back.
signal paused_for(seat: int)
signal resumed()
## This machine was out of step at command `n` and has been brought back.
signal resynced(n: int)
## A desync report was written (`side` "host" or "guest", `text` the report);
## CoopSession sends it to the feedback webhook.
signal desync_written(side: String, file_name: String, text: String)
## The session is over ("saved": the host saved and quit; "closed": the host left).
signal ended(why: String)
## The host let a dropped pilot go (they sit the rest of the run out).
signal released(seat: int)
## A pilot pointed at something for the team (`what`: {"kind": "part",
## "enemy", "part"} in a fight, {"kind": "stop", "node"} on the map). Not
## part of the run's state: it's never numbered or hashed.
signal pinged(seat: int, what: Dictionary)

const VOTE_KINDS := ["node", "event"]
## Hashes the host keeps to compare against.
const KEEP_HASHES := 256

var transport: CoopTransport
var run: RunData
var fight: CombatManager
## Each seat's pilot key (host first) and current transport id.
var seat_keys: Array = []
var seat_ids: Array = []
var my_key: String = ""
var my_seat: int = -1
## The last command run here.
var n: int = 0
var paused: bool = false
var missing: Array = []
var gone: Array = []
## kind -> {seat: pick}, while a vote is open.
var votes: Dictionary = {}
var desyncs: int = 0
## Where desync reports go ("" = none, for tests).
var report_dir: String = "user://playtests/"
## Saves the run for save_and_quit (CoopSession: SaveGame.save, the co-op slot).
var save_run: Callable
## The game's screens step fights (attacks hit by hit, the enemy turn action
## by action), so a command can take a moment to play out here. `ui`: fights
## are stepped by the combat screen (no enemy turn resolving at once);
## `apply_fight`: how the screen runs a fight command (paced, animated);
## `busy`: whether it's still playing the last one out (the next waits; the
## screen calls settled() when it's done). Every machine hashes at the same
## point: once a command has fully played out.
var ui: bool = false
var apply_fight: Callable
var busy: Callable
## The fight-start lines (location modifiers, Alert...) for the combat log.
var fight_lines: Array[String] = []
var _queue: Array = []
var _unsettled := false

# the host's
var _base: Dictionary = {}
var _since: Array = []
var _hashes: Dictionary = {}
var _known: Dictionary = {} # key -> transport id, from "me"
var _replaying := false

func _init(t: CoopTransport, key: String) -> void:
	my_key = key
	attach(t)

## Uses `t` from now on (a fresh connection after a drop).
func attach(t: CoopTransport) -> void:
	transport = t
	t.received.connect(_on_msg)
	t.peer_left.connect(_on_left)
	t.joined.connect(func(): t.send(t.host_id, {"t": "me", "key": my_key}))
	t.failed.connect(func(why): if why == "closed": ended.emit("closed"))

func is_host() -> bool:
	return transport.is_host()

## The host: whether every pilot in `keys` has said who they are.
func everyone_here(keys: Array) -> bool:
	return keys.all(func(k): return k == my_key or _known.has(k))

## The host starts the run for everyone. `keys`: each seat's pilot key, the
## run's pilots in that order.
func host_start(r: RunData, keys: Array) -> void:
	run = r
	seat_keys = keys.duplicate()
	seat_ids = keys.map(func(k): return transport.my_id if k == my_key else int(_known.get(k, 0)))
	for k in range(run.pilot_count()):
		run.pilots[k].id = int(seat_ids[k])
		run.pilots[k].key = str(seat_keys[k])
	my_seat = seat_keys.find(my_key)
	run.set_home(my_seat)
	_after_load()
	_checkpoint()
	transport.broadcast({"t": "start", "base": _base, "keys": seat_keys})
	CrashLog.crumb("Co-op: hosting %d pilots" % seat_keys.size())
	started.emit()

## Sends this pilot's command to be run by everyone.
func submit(cmd: Dictionary) -> void:
	if paused or run == null:
		return
	if is_host():
		_sequence(my_seat, cmd)
	else:
		transport.send(transport.host_id, {"t": "cmd", "cmd": cmd})

## Done at this stop: this pilot's own part, then "ready" with their state.
func ready_up() -> void:
	if run.own_stop():
		run.own_leave()
		submit({"type": "ready", "state": RunSave.pilot_to_dict(run, my_seat, true)})
	else:
		submit({"type": "ready"})

## Sends this pilot's state (after their deployment orders).
func send_state() -> void:
	submit({"type": "state", "state": RunSave.pilot_to_dict(run, my_seat, true)})

## Points at something for the team (see `pinged`).
func ping(what: Dictionary) -> void:
	if run == null:
		return
	if is_host():
		_ping_out(my_seat, what)
	else:
		transport.send(transport.host_id, {"t": "ping", "p": what})

func _ping_out(seat: int, what: Dictionary) -> void:
	transport.broadcast({"t": "pinged", "seat": seat, "p": what})
	pinged.emit(seat, what)

## The run is over: back to the lobby (the connection stays; the next
## run starts from scratch).
func reset() -> void:
	run = null
	fight = null
	n = 0
	paused = false
	missing = []
	gone = []
	votes = {}
	_queue = []
	_unsettled = false
	_base = {}
	_since = []
	_hashes = {}
	apply_fight = Callable()
	busy = Callable()

func vote(kind: String, pick) -> void:
	submit({"type": "vote", "kind": kind, "pick": pick})

## Whether this pilot has voted in the open vote of `kind`.
func voted(kind: String, seat: int = my_seat) -> bool:
	return votes.get(kind, {}).has(seat)

## The host lets a dropped pilot go: they sit out from here (their turns end
## by themselves, the team stops waiting for them).
func release(seat: int) -> void:
	if is_host() and seat > 0 and not gone.has(seat):
		paused = false # the release itself must go through
		_sequence(my_seat, {"type": "release", "seat": seat})

## The host saves the run (their co-op slot) and ends the session for all.
func save_and_quit() -> void:
	if not is_host():
		return
	if save_run.is_valid():
		save_run.call(run)
	transport.broadcast({"t": "end", "why": "saved"})
	transport.close()
	ended.emit("saved")

func pilot_name(seat: int) -> String:
	return run.pilot_name(seat) if run != null else "Pilot %d" % (seat + 1)

## The state every machine must agree on: the team's run, each pilot settled
## at this stop (not one still busy at their own screen), and the fight.
func state_hash() -> String:
	return state_text().md5_text()

const PILOT_KEYS := ["mech_path", "mech", "frame", "base_bounds", "cargo", "bench", "scraps", "stats", "rng_state", "reward",
	"shop", "cargo_upgrades", "cells_bought", "repair_pool", "parts_seen", "orders", "mods", "pilots", "seat0", "resumes"]

func state_text() -> String:
	if run == null:
		return ""
	var d := RunSave.to_dict(run)
	for k in PILOT_KEYS:
		d.erase(k)
	var log: Array = []
	for e in d.get("fight_log", []):
		var c: Dictionary = e.duplicate()
		c.erase("replay") # each machine's own recording
		log.append(c)
	d["fight_log"] = log
	var ps := []
	for k in range(run.pilot_count()):
		ps.append(RunSave.pilot_to_dict(run, k, true) if _settled(k) else "-")
	var out := JSON.stringify({"run": d, "pilots": ps, "votes": votes, "gone": gone})
	if fight != null:
		out += "\n" + CoopFight.fingerprint(fight)
	return out

func _settled(seat: int) -> bool:
	if run.own_stop() and not run.pilots[seat].ready:
		return false
	return not run.pilot_orders_pending(seat)

# ---------- the host ----------

func _sequence(seat: int, cmd: Dictionary) -> void:
	if run == null or paused or gone.has(seat) or not _valid(seat, cmd):
		return
	var e := {"n": _last_n() + 1, "seat": seat, "cmd": cmd}
	transport.broadcast({"t": "do", "e": e})
	_since.append(e)
	_queue.append(e)
	pump()

## The last command numbered (run here or waiting to be).
func _last_n() -> int:
	return int(_queue[-1]["n"]) if not _queue.is_empty() else n

## Runs the commands waiting, in order, each once the last has played out.
func pump() -> void:
	while not _queue.is_empty() and not _unsettled:
		var e: Dictionary = _queue.pop_front()
		if int(e["n"]) != n + 1:
			continue # already have it (a resync carried it)
		_apply(e)
		if _busy():
			_unsettled = true
			return
		_settle()

## The screen has finished playing the last command out.
func settled() -> void:
	if not _unsettled:
		return
	_unsettled = false
	_settle()
	pump()

func _busy() -> bool:
	return busy.is_valid() and busy.call()

## A command has fully played out here: what follows from it by itself, then
## the hash (the host keeps it; a guest sends it).
func _settle() -> void:
	_after()
	if _busy(): # a released pilot's turn ended and the enemy turn is playing out
		_unsettled = true
		return
	if _replaying:
		return
	if is_host():
		_hashes[n] = state_hash()
		_hashes.erase(n - KEEP_HASHES)
		if fight == null and votes.is_empty() and _queue.is_empty():
			_checkpoint()
	else:
		transport.send(transport.host_id, {"t": "hash", "n": n, "h": state_hash()})

func _valid(seat: int, cmd: Dictionary) -> bool:
	match str(cmd.get("type", "")):
		"vote":
			return VOTE_KINDS.has(cmd.get("kind", ""))
		"ready", "state":
			return fight == null
		"release":
			return seat == 0
		_:
			return fight != null

func _checkpoint() -> void:
	_base = {"run": RunSave.to_dict(run), "n": n, "gone": gone.duplicate()}
	_since.clear()

func _resync(id: int, reason: String) -> void:
	transport.send(id, {"t": "sync", "base": _base, "since": _since, "keys": seat_keys, "why": reason})

func _on_left(id: int) -> void:
	if run == null or not is_host() or run.is_over():
		return
	var seat := seat_ids.find(id)
	if seat < 0 or gone.has(seat) or missing.has(seat):
		return
	missing.append(seat)
	paused = true
	transport.broadcast({"t": "pause", "seat": seat})
	CrashLog.crumb("Co-op: %s dropped; waiting" % pilot_name(seat))
	paused_for.emit(seat)

func _on_me(id: int, key: String) -> void:
	_known[key] = id
	var seat := seat_keys.find(key)
	if run == null or seat < 0:
		return
	seat_ids[seat] = id
	if missing.has(seat): # back: bring them up to date, and go on once everyone is
		_resync(id, "rejoin")
		missing.erase(seat)
		if missing.is_empty():
			paused = false
			transport.broadcast({"t": "resume"})
			CrashLog.crumb("Co-op: %s is back" % pilot_name(seat))
			resumed.emit()

func _on_hash(from: int, at: int, h: String) -> void:
	if not _hashes.has(at) or _hashes[at] == h:
		return
	var seat := seat_ids.find(from)
	desyncs += 1
	_write_report("host", at, "pilot %d (%s) was out of step at command %d" % [seat, pilot_name(seat), at])
	_resync(from, "desync")

# ---------- everyone ----------

func _on_msg(from: int, m: Dictionary) -> void:
	match str(m.get("t", "")):
		"me":
			if is_host():
				_on_me(from, str(m.get("key", "")))
		"cmd":
			if is_host() and seat_ids.has(from):
				_sequence(seat_ids.find(from), m.get("cmd", {}))
		"ping":
			if is_host() and seat_ids.has(from) and run != null:
				_ping_out(seat_ids.find(from), m.get("p", {}))
		"pinged":
			if not is_host() and run != null:
				pinged.emit(int(m.get("seat", -1)), m.get("p", {}))
		"hash":
			if is_host():
				_on_hash(from, int(m.get("n", -1)), str(m.get("h", "")))
		"start":
			_load_base(m["base"], m["keys"])
			CrashLog.crumb("Co-op: joined, seat %d of %d" % [my_seat, seat_keys.size()])
			started.emit()
		"do":
			if run == null:
				return # the run's over here (back in the lobby)
			_queue.append(m["e"])
			pump()
		"sync":
			if str(m.get("why", "")) == "desync":
				desyncs += 1
				_write_report("guest", n, "resynced by the host")
			_load_base(m["base"], m["keys"])
			_replaying = true # everything at once: no screen plays it out
			for e in m.get("since", []):
				if int(e["n"]) == n + 1:
					_apply(e)
					_after()
			_replaying = false
			_queue = _queue.filter(func(q): return int(q["n"]) > n)
			_unsettled = false
			resynced.emit(n)
			transport.send(transport.host_id, {"t": "hash", "n": n, "h": state_hash()})
			pump()
		"pause":
			paused = true
			missing.append(int(m["seat"]))
			paused_for.emit(int(m["seat"]))
		"resume":
			paused = false
			missing.clear()
			resumed.emit()
		"end":
			paused = true
			ended.emit(str(m.get("why", "closed")))

func _load_base(base: Dictionary, keys: Array) -> void:
	seat_keys = keys.duplicate()
	my_seat = seat_keys.find(my_key)
	var d: Dictionary = base["run"]
	run = RunSave.from_dict(d, _location(str(d.get("location_id", ""))), d.get("mission", {}))
	run.set_home(my_seat)
	n = int(base["n"])
	gone = base.get("gone", []).duplicate()
	votes = {}
	fight = null
	_unsettled = false
	_after_load()

## Runs a numbered command (every machine).
func _apply(e: Dictionary) -> void:
	n = int(e["n"])
	var seat := int(e["seat"])
	var cmd: Dictionary = e["cmd"]
	match str(cmd.get("type", "")):
		"vote":
			var kind: String = cmd["kind"]
			if not _vote_open(kind) or votes.get(kind, {}).has(seat):
				applied.emit(n, seat, {"type": "late_vote"}) # a vote after its vote settled (a double click, a slow line): nothing
				return
			var box: Dictionary = votes.get(kind, {})
			box[seat] = cmd["pick"]
			votes[kind] = box
			if range(run.pilot_count()).all(func(k): return gone.has(k) or box.has(k)):
				votes.erase(kind)
				var r: Dictionary = run.vote_node(box) if kind == "node" else run.vote_event(box)
				r["kind"] = kind
				r["picks"] = box # seat -> what they picked, for the screens' markers and roll
				vote_settled.emit(r)
		"ready":
			if not run.pilots[seat].ready and (run.own_stop() or (run.phase == RunData.PHASE_EVENT and run.event.get("resolved", false))):
				if cmd.has("state"):
					run.set_pilot_state(seat, cmd["state"])
				run.pilot_left(seat)
		"state":
			run.set_pilot_state(seat, cmd["state"])
			if run.pilot_orders_in(seat): # a route order rebuilt the team's map: votes on the old one are void
				votes.erase("node")
		"release":
			var k := int(cmd["seat"])
			if not gone.has(k):
				gone.append(k)
			missing.erase(k)
			paused = not missing.is_empty()
			released.emit(k)
		_:
			if fight != null:
				var c := cmd.duplicate()
				c["pilot"] = seat
				_fight_apply(c)
	applied.emit(n, seat, cmd)

## Whether a vote of `kind` can be cast now (the same on every machine:
## it's checked as the vote is run, in order).
func _vote_open(kind: String) -> bool:
	if fight != null or run.is_over():
		return false
	match kind:
		"node":
			return run.phase == RunData.PHASE_MAP and not run.available_nodes().is_empty()
		"event":
			return run.phase == RunData.PHASE_EVENT and not run.event.get("resolved", false)
	return false

## A fight command: through the screen when there is one, else at once (an
## enemy turn it starts resolving at once too).
func _fight_apply(c: Dictionary) -> void:
	if apply_fight.is_valid() and not _replaying:
		apply_fight.call(c)
		return
	fight.apply(c)
	_drive_enemy_turn()

## Resolves an enemy turn nobody is stepping (no screen, or a resync).
func _drive_enemy_turn() -> void:
	if fight == null or fight.auto_resolve_enemy_turn or fight.phase != CombatManager.Phase.ENEMY_TURN:
		return
	var guard := 0
	while guard < 64:
		guard += 1
		var action := fight.next_enemy_action()
		if action.is_empty():
			break
		fight.execute_enemy_action(action)
	fight.finish_enemy_turn()

## What follows by itself from a command: a released pilot's turn ends and
## their stop is done, a finished fight goes to the run, a fight starts.
func _after() -> void:
	if fight != null:
		var guard := 0
		while not fight.is_game_over() and fight.phase == CombatManager.Phase.PLAYER_TURN and guard < 8:
			guard += 1
			var idle: Array = gone.filter(func(k): return not fight.pilot_done(k))
			if idle.is_empty() or _busy():
				break
			_fight_apply({"type": "end_turn", "pilot": int(idle[0])})
		if fight.is_game_over():
			var result := fight.result
			CoopFight.finish(run, fight)
			fight = null
			fight_over.emit(result)
	if fight == null and not run.is_over():
		for k in gone:
			if not run.pilots[k].ready and (run.own_stop() or (run.phase == RunData.PHASE_EVENT and run.event.get("resolved", false))):
				run.pilot_left(k)
	_after_load()

func _after_load() -> void:
	if fight == null and run != null and not run.is_over() and run.phase == RunData.PHASE_FIGHT:
		fight = CoopFight.build(run, my_seat, not ui, fight_lines)
		if not _replaying:
			fight_started.emit(fight)

func _write_report(side: String, at: int, what: String) -> void:
	CrashLog.crumb("Co-op desync: " + what)
	if report_dir == "":
		return
	DirAccess.make_dir_recursive_absolute(report_dir)
	var stamp := Time.get_datetime_string_from_system(false, true).replace(":", "-").replace(" ", "_")
	var f := FileAccess.open(report_dir.path_join("%s_desync_%s.txt" % [stamp, side]), FileAccess.WRITE)
	if f == null:
		return
	var text := "Co-op desync (%s, build %s)\n%s\nseat %d of %d, command %d\n\n%s\n" % [side, BuildInfo.version(), what, my_seat, seat_keys.size(), at, state_text()]
	f.store_string(text)
	f.close()
	desync_written.emit(side, "%s_desync_%s.txt" % [stamp, side], text)

static func _location(id: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://data/sectors.json"))
	for l in parsed.get("locations", []):
		if l.get("id", "") == id:
			return l
	return {}
