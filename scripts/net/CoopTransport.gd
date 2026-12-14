class_name CoopTransport
extends RefCounted
## The connection under co-op (Frontlines Co-op, Phase 21.1): a lobby of up
## to 4 pilots, one of them the host, passing plain messages (Dictionaries of
## numbers, strings, arrays) reliably and in order. Star-shaped: a guest's
## messages go through the host, which relays any addressed to another guest.
## Two kinds behind this interface: LocalTransport (ENet on this computer:
## two windows, or headless processes in tests) and SteamTransport (Steam
## lobbies, friends' invites, Steam Networking Messages). Nothing here knows
## about the game; CoopSession builds on it.
## Call poll() every frame.

## We opened a lobby (we're the host).
signal hosted()
## We're in someone's lobby (a guest), and know our id.
signal joined()
## Another pilot came in / left (or dropped).
signal peer_joined(id: int)
signal peer_left(id: int)
## A message from `from`.
signal received(from: int, msg: Dictionary)
## Couldn't host or join, or the host went away: a short reason ("version", "full", "closed", ...).
signal failed(reason: String)

const MAX_PILOTS := 4
const TO_ALL := 0

## This pilot's id, the host's, and every other pilot's in the lobby.
var my_id: int = 0
var host_id: int = 0
var peers: Array[int] = []
## The game build in use (lobbies only take the host's build: BuildInfo.version()).
var build: String = ""

func _init() -> void:
	build = BuildInfo.version()

func is_host() -> bool:
	return my_id != 0 and my_id == host_id

func is_open() -> bool:
	return my_id != 0

## Opens a lobby for up to `max_pilots`.
func host(_max_pilots: int = MAX_PILOTS) -> void:
	pass

## Joins a lobby (a "host:port" address for LocalTransport, a lobby id for Steam).
func join(_target) -> void:
	pass

## Sends `msg` to one pilot, or TO_ALL (everyone but us).
func send(_to: int, _msg: Dictionary) -> void:
	pass

func broadcast(msg: Dictionary) -> void:
	send(TO_ALL, msg)

## Runs the network: delivers what came in (signals).
func poll() -> void:
	pass

func close() -> void:
	pass

## A pilot's display name (their Steam name; "Pilot N" locally).
func name_of(id: int) -> String:
	return "Pilot %d" % id

## The lobby in Steam's launch arguments ("+connect_lobby <id>", what Steam
## passes when a friend accepts an invite or joins while the game is closed), or 0.
static func launch_lobby(args: PackedStringArray) -> int:
	var i := args.find("+connect_lobby")
	if i >= 0 and i + 1 < args.size() and args[i + 1].is_valid_int():
		return int(args[i + 1])
	return 0

static func encode(envelope: Dictionary) -> PackedByteArray:
	return var_to_bytes(envelope)

## The envelope in `bytes`, or {} for anything that isn't one (objects are refused).
static func decode(bytes: PackedByteArray) -> Dictionary:
	var v = bytes_to_var(bytes)
	return v if typeof(v) == TYPE_DICTIONARY else {}

# ---------- shared by both kinds: envelopes and the host's relay ----------
## An envelope: {"f": from, "to": to, "m": msg} (or a control message {"c": ...}).

## The host got `env` from a guest: deliver it here, pass it on, or both.
func _route(env: Dictionary) -> void:
	var to := int(env.get("to", TO_ALL))
	var from := int(env.get("f", 0))
	if to == TO_ALL:
		for p in peers:
			if p != from:
				_raw_send(p, env)
		received.emit(from, env.get("m", {}))
	elif to == my_id:
		received.emit(from, env.get("m", {}))
	elif peers.has(to):
		_raw_send(to, env)

## Puts an envelope on the wire to one peer (each kind does its own).
func _raw_send(_peer: int, _env: Dictionary) -> void:
	pass

## send() for both kinds: the host sends direct; a guest sends via the host.
func _send_envelope(to: int, msg: Dictionary) -> void:
	if not is_open():
		return
	var env := {"f": my_id, "to": to, "m": msg}
	if is_host():
		if to == TO_ALL:
			for p in peers:
				_raw_send(p, env)
		elif peers.has(to):
			_raw_send(to, env)
	else:
		_raw_send(host_id, env)
