class_name TestCoopSync
extends RefCounted
## Lockstep co-op (CoopSync, Phase 21.5) over LocalTransport, every machine
## in this process with its own run: whole runs for 2 and 4 pilots stay in
## step to the end, a forced desync is caught and mended, a pilot who drops
## pauses everyone and comes back in step, the host can release them.

const PORT := 24640

## A table of machines: [{"sync": CoopSync, "t": transport, "sent": n}].
static func _table(pilots: int, port: int, seed_value: int = -1, ui_seats: Array = []) -> Array:
	var out := []
	var host := LocalTransport.new(port)
	host.host(pilots)
	out.append({"t": host, "sync": CoopSync.new(host, "k0"), "sent": -1})
	for i in range(1, pilots):
		var g := LocalTransport.new(port)
		out.append({"t": g, "sync": CoopSync.new(g, "k%d" % i), "sent": -1})
		g.join("127.0.0.1:%d" % port)
	for i in range(out.size()):
		out[i]["sync"].report_dir = ""
		if ui_seats.has(i):
			_fake_screen(out[i])
	var keys := range(pilots).map(func(i): return "k%d" % i)
	_pump(out, func(): return out[0]["sync"].everyone_here(keys))
	var run := RunData.new(_location(), _mech(), 77 + pilots if seed_value < 0 else seed_value, _mission())
	for i in range(1, pilots):
		run.add_pilot(_mech(), 0, "P%d" % (i + 1))
	out[0]["sync"].host_start(run, keys)
	_pump(out, func(): return out.all(func(m): return m["sync"].run != null))
	return out

## A stand-in for the combat screen: fight commands start paced, and the
## machine steps them (hit by hit, the enemy turn action by action) a little
## at a time, as the screen's animations do, telling the sync when it's done.
static func _fake_screen(m: Dictionary) -> void:
	var s: CoopSync = m["sync"]
	s.ui = true
	s.apply_fight = func(c): return s.fight.apply(c.merged({"paced": true}))
	s.busy = func(): return s.fight != null and (s.fight.has_pending_attack() or s.fight.phase == CombatManager.Phase.ENEMY_TURN)
	m["screen"] = true

## One animation step of a fake screen.
static func _screen_step(m: Dictionary) -> void:
	if not m.has("screen"):
		return
	var s: CoopSync = m["sync"]
	var f := s.fight
	if f == null or not s._unsettled:
		return
	if f.has_pending_attack():
		var h := f.next_hit()
		if h.is_empty() or int(h.get("hits_left", 0)) <= 0:
			f.finish_attack()
	elif f.phase == CombatManager.Phase.ENEMY_TURN:
		var action := f.next_enemy_action()
		if action.is_empty():
			f.finish_enemy_turn()
		else:
			f.begin_enemy_attack(action)
	m["steps"] = int(m.get("steps", 0)) + 1
	if not (f.has_pending_attack() or f.phase == CombatManager.Phase.ENEMY_TURN):
		s.settled()

static func _mission() -> Dictionary:
	var missions: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/missions.json"))["missions"]
	var m: Dictionary = missions["assault"].duplicate(true)
	m["id"] = "assault"
	return m

static func _location() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://data/sectors.json"))["locations"][1]

static func _mech() -> MechData:
	return DataLoader.load_mech_from_file("res://tests/fixtures/bastion_classic.json")

static func _pump(table: Array, done: Callable, rounds: int = 400) -> void:
	for i in range(rounds):
		for m in table:
			m["t"].poll()
		if done.call():
			return
		OS.delay_msec(1)

## One machine's bot: acts for its own pilot when it's their move and its
## last command has come back. Returns whether it sent something.
static func _bot(m: Dictionary) -> bool:
	var s: CoopSync = m["sync"]
	if s.paused or s.run == null or s.run.is_over() or s.n <= int(m["sent"]):
		return false
	var run := s.run
	var me := s.my_seat
	var cmd := {}
	if s.fight != null:
		var f := s.fight
		if f.is_game_over() or f.phase != CombatManager.Phase.PLAYER_TURN or f.pilot_done(me):
			return false
		var box := {}
		f.as_pilot(me, func():
			var mech := f.player_mech
			for card in f.hand_cards():
				if not f.can_play(card) or mech.current_heat + f.effective_cost(card) > mech.max_heat:
					continue
				if card.is_attack():
					for w in f.enemies:
						if not w.is_defeated() and not w.non_destroyed_components().is_empty():
							box["cmd"] = f.play_command(card, w, w.non_destroyed_components()[0])
							return
				elif card.can_support() and me > 0 and not f.players()[0].non_destroyed_components().is_empty():
					box["cmd"] = f.support_command(card, 0, f.players()[0].non_destroyed_components()[0])
					return
				else:
					box["cmd"] = f.play_command(card)
					return
			box["cmd"] = {"type": "end_turn"})
		cmd = box.get("cmd", {"type": "end_turn"})
	else:
		match run.phase:
			RunData.PHASE_MAP:
				if not s.voted("node"):
					var opts := run.available_nodes()
					if opts.is_empty():
						return false
					cmd = {"type": "vote", "kind": "node", "pick": opts[me % opts.size()]}
			RunData.PHASE_EVENT:
				if not run.event.get("resolved", false):
					if not s.voted("event"):
						var vis := RunEvents.visible_choices(run).filter(func(v): return RunEvents.affordable(run, v["choice"]))
						if vis.is_empty():
							return false
						cmd = {"type": "vote", "kind": "event", "pick": vis[me % vis.size()]["index"]}
				elif not run.pilot_ready(me):
					m["sent"] = s.n
					s.ready_up()
					return true
			_:
				if run.own_stop() and not run.pilot_ready(me):
					if run.phase == RunData.PHASE_REPAIR:
						for c in run.player_mech.components:
							run.repair(c, 999)
					m["sent"] = s.n
					s.ready_up()
					return true
	if cmd.is_empty():
		return false
	# a command the rules turn down still takes a number and changes nothing: don't send it forever
	if s.fight != null and cmd == m.get("last", {}):
		m["repeats"] = int(m.get("repeats", 0)) + 1
		if int(m["repeats"]) >= 3:
			cmd = {"type": "end_turn"}
			m["repeats"] = 0
	else:
		m["repeats"] = 0
	m["last"] = cmd
	m["sent"] = s.n # noted first: the host's own command runs at once
	s.submit(cmd)
	return true

## Plays until the run is over everywhere (or `until` says stop). Returns
## whether every machine's state matched at the end.
static func _play(table: Array, until: Callable = Callable(), steps: int = 6000) -> void:
	for i in range(steps):
		for m in table:
			_screen_step(m)
			_bot(m)
		for k in range(3):
			for m in table:
				m["t"].poll()
		if table.all(func(m): return m["sync"].run.is_over()):
			return
		if until.is_valid() and until.call():
			return

static func _same(table: Array) -> bool:
	var h: String = table[0]["sync"].state_hash()
	return table.all(func(m): return m["sync"].state_hash() == h and m["sync"].n == table[0]["sync"].n)

static func run_all(t: TestContext) -> void:
	for pilots in [2, 4]:
		t.group("Co-op lockstep: a whole run, %d pilots" % pilots)
		var table := _table(pilots, PORT + pilots)
		t.assert_true(table.all(func(m): return m["sync"].run != null and m["sync"].run.pilot_count() == pilots), "every machine has the run")
		t.assert_eq(table.map(func(m): return m["sync"].my_seat), range(pilots), "each in their own seat")
		var fights := {"n": 0}
		table[0]["sync"].fight_started.connect(func(_f): fights["n"] += 1)
		_play(table)
		var host: CoopSync = table[0]["sync"]
		t.assert_true(host.run.is_over(), "the run plays to its end (%s after %d commands)" % [host.run.end_cause if host.run.end_cause != "" else "cleared", host.n])
		t.assert_true(fights["n"] >= 2, "with fights (%d)" % fights["n"])
		_pump(table, func(): return _same(table))
		t.assert_true(_same(table), "every machine ends in the same state")
		t.assert_eq(table.map(func(m): return m["sync"].desyncs).reduce(func(a, b): return a + b, 0), 0, "with no desync along the way")
		for m in table:
			m["t"].close()

	t.group("Co-op lockstep: screens play fights out at their own pace")
	var st := _table(3, PORT + 40, 91, [0, 2])
	_play(st)
	_pump(st, func(): return _same(st))
	t.assert_true(st[0]["sync"].run.is_over(), "a run with two stepping screens and one without plays to its end")
	t.assert_true(int(st[0].get("steps", 0)) > 10 and int(st[2].get("steps", 0)) > 10, "the screens stepped the fights (%d, %d steps) while the sync held the next commands" % [int(st[0].get("steps", 0)), int(st[2].get("steps", 0))])
	t.assert_true(_same(st) and st.all(func(m): return m["sync"].desyncs == 0), "all in step, no desync")
	for m in st:
		m["t"].close()

	t.group("Co-op lockstep: a desync is caught and mended")
	var dt := _table(2, PORT + 10)
	var g: CoopSync = dt[1]["sync"]
	_play(dt, func(): return g.fight != null and g.fight.turn_number >= 2)
	t.assert_true(g.fight != null, "into a fight")
	g.fight.enemies[0].components[0].current_hp -= 1 # this machine goes out of step
	var seen := {"r": false}
	g.resynced.connect(func(_n): seen["r"] = true)
	var before: int = dt[0]["sync"].n
	_play(dt, func(): return seen["r"] or dt[0]["sync"].n > before + 30)
	t.assert_true(seen["r"], "the host sees the hashes differ and resyncs the guest")
	t.assert_true(dt[0]["sync"].desyncs >= 1 and g.desyncs >= 1, "both count it (and would write a report)")
	_pump(dt, func(): return _same(dt))
	t.assert_true(_same(dt), "and they're in step again")
	_play(dt)
	_pump(dt, func(): return _same(dt))
	t.assert_true(dt[0]["sync"].run.is_over() and _same(dt), "to the end of the run")
	for m in dt:
		m["t"].close()

	t.group("Co-op lockstep: a pilot drops and comes back")
	var rt := _table(3, PORT + 20)
	var gs: CoopSync = rt[2]["sync"]
	_play(rt, func(): return gs.fight != null and gs.fight.turn_number >= 2)
	var paused := {"seat": -1}
	rt[1]["sync"].paused_for.connect(func(seat): paused["seat"] = seat)
	rt[2]["t"].close()
	_pump(rt, func(): return rt[0]["sync"].paused and rt[1]["sync"].paused)
	t.assert_true(rt[0]["sync"].paused and rt[1]["sync"].paused, "everyone waits for them")
	t.assert_eq(paused["seat"], 2, "and knows who")
	var at: int = rt[0]["sync"].n
	for i in range(30):
		_bot(rt[0])
		_bot(rt[1])
		_pump(rt.slice(0, 2), func(): return false, 3)
	t.assert_eq(rt[0]["sync"].n, at, "nobody plays while they're gone")
	var back := LocalTransport.new(PORT + 20)
	rt[2]["t"] = back
	gs.attach(back)
	back.join("127.0.0.1:%d" % (PORT + 20))
	_pump(rt, func(): return not rt[0]["sync"].paused and not rt[1]["sync"].paused and gs.n == rt[0]["sync"].n)
	t.assert_true(not rt[0]["sync"].paused and not rt[1]["sync"].paused, "they rejoin and the game goes on")
	t.assert_true(_same(rt), "in step")
	_play(rt)
	_pump(rt, func(): return _same(rt))
	t.assert_true(rt[0]["sync"].run.is_over() and _same(rt), "to the end of the run")
	for m in rt:
		m["t"].close()

	t.group("Co-op lockstep: the host releases a pilot")
	var lt := _table(2, PORT + 30)
	_play(lt, func(): return lt[1]["sync"].fight != null and lt[1]["sync"].fight.turn_number >= 2)
	lt[1]["t"].close()
	_pump(lt, func(): return lt[0]["sync"].paused)
	lt[0]["sync"].release(1)
	t.assert_true(not lt[0]["sync"].paused and lt[0]["sync"].gone.has(1), "released: the host plays on")
	var solo := lt.slice(0, 1)
	_play(solo)
	t.assert_true(lt[0]["sync"].run.is_over(), "to the end, the released pilot's turns ending by themselves")
	lt[0]["t"].close()
