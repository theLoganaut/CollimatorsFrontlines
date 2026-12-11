class_name SteamTransport
extends CoopTransport
## Co-op over Steam (Phase 21.1): a friends-only Steam lobby (the host opens
## it; friends join through an invite or from their friends list, which
## CoopSession hears as Steam's join_requested), and Steam Networking
## Messages between the members (reliable, in order, channel 0). Ids are
## Steam ids. The lobby carries the host's build ("build"): a guest on
## another build leaves at once ("version").
## Not tried between two of Logan's machines (one Steam account can't be on
## two at once); first tested with friends (Co-op - Playtest with friends).

const CHANNEL := 0
const SEND_RELIABLE := 8 # k_nSteamNetworkingSend_Reliable
const SEND_AUTO_RESTART := 32 # k_nSteamNetworkingSend_AutoRestartBrokenSession
const LOBBY_FRIENDS_ONLY := 1
const ENTERED := 1
const LEFT := 2
const DISCONNECTED := 4
const KICKED := 8
const BANNED := 16
## Lobby data that marks a Frontlines co-op lobby.
const GAME_KEY := "frontlines_coop"

var _steam: Object
var lobby_id: int = 0
var _max := MAX_PILOTS
var _hello_sent := false

func _init() -> void:
	super._init()
	_steam = SteamService.api()
	if _steam == null:
		return
	_steam.lobby_created.connect(_on_lobby_created)
	_steam.lobby_joined.connect(_on_lobby_joined)
	_steam.lobby_chat_update.connect(_on_chat_update)
	_steam.network_messages_session_request.connect(_on_session_request)
	_steam.network_messages_session_failed.connect(_on_session_failed)

static func available() -> bool:
	return SteamService.api() != null

func host(max_pilots: int = MAX_PILOTS) -> void:
	if _steam == null:
		failed.emit("steam")
		return
	_max = clampi(max_pilots, 1, MAX_PILOTS)
	_steam.createLobby(LOBBY_FRIENDS_ONLY, _max)

func join(target) -> void:
	if _steam == null:
		failed.emit("steam")
		return
	_steam.joinLobby(int(target))

## Steam's invite dialog for this lobby.
func invite_friends() -> void:
	if _steam != null and lobby_id != 0:
		_steam.activateGameOverlayInviteDialog(lobby_id)

func name_of(id: int) -> String:
	if _steam == null:
		return super.name_of(id)
	return _steam.getPersonaName() if id == my_id else _steam.getFriendPersonaName(id)

func _on_lobby_created(connect: int, id: int) -> void:
	if connect != 1:
		failed.emit("steam lobby (%d)" % connect)
		return
	lobby_id = id
	my_id = _steam.getSteamID()
	host_id = my_id
	_steam.setLobbyData(id, "game", GAME_KEY)
	_steam.setLobbyData(id, "build", build)
	_steam.setLobbyJoinable(id, true)
	hosted.emit()

func _on_lobby_joined(id: int, _permissions: int, _locked: bool, response: int) -> void:
	if response != 1:
		failed.emit({2: "closed", 4: "full", 5: "closed"}.get(response, "join (%d)" % response))
		return
	if host_id != 0 and lobby_id == id:
		return # our own lobby (the host gets this too)
	lobby_id = id
	my_id = _steam.getSteamID()
	host_id = _steam.getLobbyOwner(id)
	if host_id == my_id:
		return
	if _steam.getLobbyData(id, "build") != build:
		failed.emit("version")
		close()
		return
	peers.clear()
	for i in range(_steam.getNumLobbyMembers(id)):
		var m: int = _steam.getLobbyMemberByIndex(id, i)
		if m != my_id:
			peers.append(m)
	joined.emit()
	for p in peers:
		peer_joined.emit(p)
	_raw_send(host_id, {"c": "hi"}) # opens the session with the host

func _on_chat_update(id: int, changed: int, _by: int, state: int) -> void:
	if id != lobby_id or changed == my_id:
		return
	if state & ENTERED:
		if not peers.has(changed):
			if is_host() and peers.size() + 1 >= _max:
				return # Steam's lobby cap refuses past max anyway
			peers.append(changed)
			peer_joined.emit(changed)
	elif state & (LEFT | DISCONNECTED | KICKED | BANNED):
		if changed == host_id:
			failed.emit("closed")
			close()
			return
		peers.erase(changed)
		_steam.closeSessionWithUser(changed)
		peer_left.emit(changed)

## Only lobby members may open a session.
func _on_session_request(remote: int) -> void:
	if remote == host_id or peers.has(remote):
		_steam.acceptSessionWithUser(remote)

func _on_session_failed(_reason: int, remote: int, _state: int, msg: String) -> void:
	CrashLog.crumb("Co-op: Steam session with %d failed: %s" % [remote, msg])

func _raw_send(peer: int, env: Dictionary) -> void:
	if _steam != null and peer != 0:
		_steam.sendMessageToUser(peer, encode(env), SEND_RELIABLE | SEND_AUTO_RESTART, CHANNEL)

func send(to: int, msg: Dictionary) -> void:
	_send_envelope(to, msg)

func poll() -> void:
	if _steam == null or lobby_id == 0:
		return
	for i in range(8): # up to 8 batches a frame
		var batch: Array = _steam.receiveMessagesOnChannel(CHANNEL, 32)
		if batch.is_empty():
			break
		for m in batch:
			var from := _identity(m)
			var env := decode(m.get("payload", PackedByteArray()))
			if env.is_empty() or env.has("c"):
				continue
			if is_host():
				if not peers.has(from):
					continue
				env["f"] = from # a guest can only speak for itself
				_route(env)
			elif from == host_id:
				received.emit(int(env.get("f", 0)), env.get("m", {}))

static func _identity(m: Dictionary) -> int:
	var v = m.get("identity", m.get("remote_steam_id", 0))
	if typeof(v) == TYPE_STRING:
		return int(str(v).trim_prefix("steamid:"))
	return int(v)

func close() -> void:
	if _steam != null and lobby_id != 0:
		for p in peers:
			_steam.closeSessionWithUser(p)
		_steam.leaveLobby(lobby_id)
	lobby_id = 0
	my_id = 0
	host_id = 0
	peers.clear()
