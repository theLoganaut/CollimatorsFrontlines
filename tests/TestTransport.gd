class_name TestTransport
extends RefCounted
## The co-op connection (CoopTransport, Phase 21.1) over LocalTransport: a
## host and guests in one process, messages reliable and in order (direct,
## to everyone, guest to guest through the host), joins and leaves heard by
## all, a lobby that's full or on another build refused.

const PORT := 24611

static func run_all(t: TestContext) -> void:
	t.group("co-op transport: local")
	var host := LocalTransport.new(PORT)
	var log := {}
	var all: Array = [host]
	host.host(4)
	t.assert_true(host.is_host() and host.my_id == 1, "the host opens a lobby as pilot 1")
	var guests: Array = []
	for i in range(3):
		var g := LocalTransport.new(PORT)
		g.join("127.0.0.1:%d" % PORT)
		guests.append(g)
		all.append(g)
	_pump(all, func(): return guests.all(func(g): return g.is_open()) and host.peers.size() == 3)
	t.assert_true(guests.all(func(g): return g.is_open()), "three guests joined")
	t.assert_eq(guests.map(func(g): return g.my_id), [2, 3, 4], "guests are pilots 2, 3, 4 in the order they came")
	_pump(all, func(): return guests.all(func(g): return g.peers.size() == 3))
	t.assert_true(guests.all(func(g): return g.peers.size() == 3 and g.host_id == 1), "every guest knows the whole lobby")
	for tr in all:
		log[tr.my_id] = []
		var me: int = tr.my_id
		tr.received.connect(func(from, msg): log[me].append([from, int(msg.get("n", -1))]))
	var N := 1000
	for n in range(N):
		guests[0].send(1, {"n": n})       # 2 -> host
		host.broadcast({"n": n})          # host -> all
		guests[1].send(2, {"n": n})       # 3 -> 2, through the host
	_pump(all, func(): return log[1].size() >= N and log[2].size() >= 2 * N and log[4].size() >= N, 400)
	t.assert_eq(log[1].filter(func(e): return e[0] == 2).map(func(e): return e[1]), range(N), "the host gets 2's %d messages, in order" % N)
	t.assert_eq(log[4].filter(func(e): return e[0] == 1).map(func(e): return e[1]), range(N), "a guest gets the host's broadcast, in order")
	t.assert_eq(log[2].filter(func(e): return e[0] == 3).map(func(e): return e[1]), range(N), "guest to guest goes through the host, in order, from the right sender")
	t.assert_true(log[3].filter(func(e): return e[0] == 3).is_empty(), "a broadcast isn't echoed back")
	var a_left := []
	host.peer_left.connect(func(id): a_left.append(id))
	guests[0].peer_left.connect(func(id): a_left.append(-id))
	guests[2].close()
	_pump(all, func(): return a_left.size() >= 2)
	t.assert_true(a_left.has(4) and a_left.has(-4), "a guest leaving is heard by the host and the others")
	t.assert_eq(host.peers.size(), 2, "the host's lobby is down to three pilots")
	# full lobby
	var small := LocalTransport.new(PORT + 1)
	small.host(2)
	var g1 := LocalTransport.new(PORT + 1)
	g1.join("127.0.0.1:%d" % (PORT + 1))
	var g2 := LocalTransport.new(PORT + 1)
	var why := []
	g2.failed.connect(func(r): why.append(r))
	_pump([small, g1], func(): return g1.is_open())
	g2.join("127.0.0.1:%d" % (PORT + 1))
	_pump([small, g1, g2], func(): return not why.is_empty())
	t.assert_eq(why, ["full"], "a full lobby refuses the next pilot")
	# another build
	var other := LocalTransport.new(PORT + 1)
	other.build = "0.0.0-other"
	var why2 := []
	other.failed.connect(func(r): why2.append(r))
	g1.close()
	_pump([small], func(): return small.peers.is_empty())
	other.join("127.0.0.1:%d" % (PORT + 1))
	_pump([small, other], func(): return not why2.is_empty())
	t.assert_eq(why2, ["version"], "a pilot on another build is refused")
	for tr in all + [small, g2, other]:
		tr.close()

## Polls every transport until `done` (or `rounds` × 5 ms).
static func _pump(list: Array, done: Callable, rounds: int = 200) -> void:
	for i in range(rounds):
		for tr in list:
			tr.poll()
		if done.call():
			return
		OS.delay_msec(5)
