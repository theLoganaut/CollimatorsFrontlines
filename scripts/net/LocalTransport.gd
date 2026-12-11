class_name LocalTransport
extends CoopTransport
## Co-op on one computer (development and tests): ENet over 127.0.0.1. The
## host listens on a port; guests join "127.0.0.1:port". Ids: the host is 1,
## guests 2.. in the order they came. Two game windows use it through
## FRONTLINES_COOP_LOCAL=host|join (CoopSession).

const DEFAULT_PORT := 24570

var _conn: ENetConnection
var _port := DEFAULT_PORT
## ENet peer <-> pilot id (the host's view), or the host's peer (a guest's).
var _peer_of: Dictionary = {}
var _id_of: Dictionary = {}
var _next_id := 2
var _host_peer: ENetPacketPeer
var _max := MAX_PILOTS
var _closing := false

func _init(port: int = DEFAULT_PORT) -> void:
	super._init()
	_port = port

func host(max_pilots: int = MAX_PILOTS) -> void:
	_max = clampi(max_pilots, 1, MAX_PILOTS)
	_conn = ENetConnection.new()
	var err := _conn.create_host_bound("127.0.0.1", _port, MAX_PILOTS, 1) # the lobby refuses past _max itself, with a reason
	if err != OK:
		_conn = null
		failed.emit("port %d busy" % _port)
		return
	my_id = 1
	host_id = 1
	hosted.emit()

func join(target) -> void:
	var parts := str(target).split(":")
	var addr := parts[0] if parts.size() > 0 and parts[0] != "" else "127.0.0.1"
	var port := int(parts[1]) if parts.size() > 1 else _port
	_conn = ENetConnection.new()
	_conn.create_host(1, 1)
	_host_peer = _conn.connect_to_host(addr, port, 1)
	if _host_peer == null:
		failed.emit("can't reach %s:%d" % [addr, port])

func _raw_send(peer: int, env: Dictionary) -> void:
	var p: ENetPacketPeer = _host_peer if not is_host() else _peer_of.get(peer, null)
	if p != null:
		p.send(0, encode(env), ENetPacketPeer.FLAG_RELIABLE)

func send(to: int, msg: Dictionary) -> void:
	_send_envelope(to, msg)

func poll() -> void:
	if _conn == null:
		return
	while true:
		var ev: Array = _conn.service(0)
		var type: int = ev[0]
		if type == ENetConnection.EVENT_NONE:
			break
		if type == ENetConnection.EVENT_ERROR:
			failed.emit("network error")
			close()
			return
		var peer: ENetPacketPeer = ev[1]
		match type:
			ENetConnection.EVENT_CONNECT:
				if is_host():
					_guest_in(peer)
			ENetConnection.EVENT_DISCONNECT:
				if is_host():
					_guest_out(peer)
				elif not _closing:
					my_id = 0
					failed.emit("closed")
					_conn = null
					return
			ENetConnection.EVENT_RECEIVE:
				var env := decode(peer.get_packet())
				if not env.is_empty():
					_on_envelope(peer, env)
		if _conn == null:
			return

func _guest_in(peer: ENetPacketPeer) -> void:
	if peers.size() + 1 >= _max:
		peer.send(0, encode({"c": "refused", "why": "full"}), ENetPacketPeer.FLAG_RELIABLE)
		peer.peer_disconnect_later()
		return
	var id := _next_id
	_next_id += 1
	_peer_of[id] = peer
	_id_of[peer] = id
	# the guest learns its id, the lobby and the build; it checks the build itself
	peer.send(0, encode({"c": "hello", "id": id, "host": my_id, "peers": peers.duplicate(), "build": build}), ENetPacketPeer.FLAG_RELIABLE)
	for p in peers:
		_raw_send(p, {"c": "in", "id": id})
	peers.append(id)
	peer_joined.emit(id)

func _guest_out(peer: ENetPacketPeer) -> void:
	var id: int = _id_of.get(peer, 0)
	if id == 0:
		return
	_id_of.erase(peer)
	_peer_of.erase(id)
	peers.erase(id)
	for p in peers:
		_raw_send(p, {"c": "out", "id": id})
	peer_left.emit(id)

func _on_envelope(peer: ENetPacketPeer, env: Dictionary) -> void:
	if env.has("c"):
		match str(env["c"]):
			"hello":
				if str(env.get("build", "")) != build:
					failed.emit("version")
					close()
					return
				my_id = int(env["id"])
				host_id = int(env["host"])
				peers.assign([host_id] + Array(env.get("peers", [])))
				joined.emit()
				for p in peers:
					if p != host_id:
						peer_joined.emit(p)
				peer_joined.emit(host_id)
			"in":
				peers.append(int(env["id"]))
				peer_joined.emit(int(env["id"]))
			"out":
				peers.erase(int(env["id"]))
				peer_left.emit(int(env["id"]))
			"refused":
				failed.emit(str(env.get("why", "refused")))
				close()
		return
	if is_host():
		env["f"] = _id_of.get(peer, 0) # a guest can only speak for itself
		_route(env)
	else:
		received.emit(int(env.get("f", 0)), env.get("m", {}))

func close() -> void:
	if _conn == null:
		return
	_closing = true
	if is_host():
		for id in _peer_of:
			(_peer_of[id] as ENetPacketPeer).peer_disconnect_now()
	elif _host_peer != null:
		_host_peer.peer_disconnect_now()
	_conn.flush()
	_conn.destroy()
	_conn = null
	my_id = 0
	peers.clear()
