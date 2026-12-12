extends SceneTree
## One co-op "machine" per process (Phase 21.8): the lockstep across real
## processes and sockets, not just inside one (TestCoopSync). Run by
## tools/coop_procs.sh, which starts a host and its guests and compares
## what each ends with. Bots play every seat (TestCoopSync._bot), with a
## stand-in for the combat screen on the guests (fights stepped hit by hit).
##   Godot --headless --path . -s tools/coop_procs.gd -- --role=host|join --pilots=2 [--seat=1] [--port=24700] [--seed=91]

func _initialize() -> void:
	var role := "host"
	var pilots := 2
	var seat := 0
	var port := 24700
	var seed_value := 91
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--role="): role = a.trim_prefix("--role=")
		elif a.begins_with("--pilots="): pilots = int(a.trim_prefix("--pilots="))
		elif a.begins_with("--seat="): seat = int(a.trim_prefix("--seat="))
		elif a.begins_with("--port="): port = int(a.trim_prefix("--port="))
		elif a.begins_with("--seed="): seed_value = int(a.trim_prefix("--seed="))
	var t := LocalTransport.new(port)
	var key := "k%d" % seat
	var s := CoopSync.new(t, key)
	s.report_dir = ""
	var m := {"t": t, "sync": s, "sent": -1}
	if role == "host":
		t.host(pilots)
	else:
		OS.delay_msec(300 * seat) # in seat order
		t.join("127.0.0.1:%d" % port)
	var keys := range(pilots).map(func(i): return "k%d" % i)
	if role != "host":
		TestCoopSync._fake_screen(m) # guests step their fights as a screen would
	var deadline := Time.get_ticks_msec() + 600000
	var started := false
	var last_n := -1
	var last_move := Time.get_ticks_msec()
	while Time.get_ticks_msec() < deadline:
		t.poll()
		if s.n != last_n:
			last_n = s.n
			last_move = Time.get_ticks_msec()
		elif s.run != null and Time.get_ticks_msec() - last_move > 20000: # stuck: say where
			var f := s.fight
			print("COOP_STALL seat=%d n=%d phase=%s node=%d ready=%s votes=%s orders=%s fight=%s unsettled=%s queue=%d" % [s.my_seat, s.n, s.run.phase, s.run.current_node_id,
				range(s.run.pilot_count()).map(func(k): return s.run.pilot_ready(k)), s.votes, range(s.run.pilot_count()).map(func(k): return s.run.pilot_orders_pending(k)),
				"none" if f == null else "phase %d turn %d done %s over %s" % [f.phase, f.turn_number, range(f.pilot_count()).map(func(k): return f.pilot_done(k)), f.is_game_over()],
				s._unsettled, s._queue.size()])
			break
		if role == "host" and not started and s.everyone_here(keys):
			var run := RunData.new(TestCoopSync._location(), TestCoopSync._mech(), seed_value, TestCoopSync._mission())
			for i in range(1, pilots):
				run.add_pilot(TestCoopSync._mech(), 0, "P%d" % (i + 1))
			s.host_start(run, keys)
			started = true
		if s.run != null:
			TestCoopSync._screen_step(m)
			TestCoopSync._bot(m)
			if s.run.is_over() and s.fight == null and s._queue.is_empty():
				# let the last messages go out before closing
				for i in range(200):
					t.poll()
					OS.delay_msec(5)
				break
		OS.delay_msec(1)
	if s.run == null:
		print("COOP_FINAL seat=%d no-run" % seat)
		quit(1)
		return
	print("COOP_FINAL seat=%d n=%d over=%s result=%d stops=%d desyncs=%d hash=%s" % [s.my_seat, s.n, s.run.is_over(), s.run.result, s.run.path.size(), s.desyncs, s.state_hash()])
	quit(0)
