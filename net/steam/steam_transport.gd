class_name SteamTransport
extends Transport
## Steam relay transport: a Steam lobby for discovery/invites + GodotSteam's SteamMultiplayerPeer
## for the data path (Steam Datagram Relay, so no port forwarding).
##
## Every Steam access is dynamic (`steam.call("name")`) behind `has_method` guards because the
## GodotSteam addon may be absent. For tests inject `steam` and `peer_factory` before host()/join().

## Host: lobby could not be created. Join failures use join_failed.
signal host_failed(reason: String)
## find_lobbies() result: Array of {lobby_id, code, world_name, host_name, members, max_members}.
signal lobbies_found(lobbies: Array)

## Steam object (GodotSteam singleton or a fake). Null = ask Platform.
var steam: Object
## Callable() -> Object producing a SteamMultiplayerPeer (or a stand-in). Null = ClassDB.
var peer_factory: Callable
var join_timeout_ms: int = SteamConstants.JOIN_TIMEOUT_MS

var _lobby_id: int = 0
var _hosting: bool = false
var _host_options: Dictionary = {}
var _creating_lobby: bool = false
var _joining_lobby_id: int = 0
var _join_deadline_ms: int = 0
var _connected: bool = false


func get_kind() -> String:
	return "steam"


func supports_invites() -> bool:
	return true


func get_lobby_id() -> int:
	return _lobby_id


func get_join_info() -> String:
	return LobbyCode.encode(_lobby_id)


# --- Host ---------------------------------------------------------------------------------------

func host(options: Dictionary) -> Error:
	if not _ensure_steam():
		return ERR_UNAVAILABLE
	var p := _make_peer()
	if p == null or not p.has_method("create_host"):
		push_warning("SteamTransport: SteamMultiplayerPeer is not available")
		return ERR_UNAVAILABLE
	var err := int(p.call("create_host", 0))
	if err != OK:
		return err as Error
	peer = p as MultiplayerPeer
	_hosting = true
	_host_options = options
	var lobby_type := SteamConstants.LOBBY_TYPE_PUBLIC if bool(options.get("lobby_public", false)) else SteamConstants.LOBBY_TYPE_FRIENDS_ONLY
	var max_players := int(options.get("max_players", Content.core_config.max_players))
	_connect_signal("lobby_created", _on_lobby_created)
	_creating_lobby = true
	steam.call("createLobby", lobby_type, max_players)
	return OK


func _on_lobby_created(result: int, lobby_id: int) -> void:
	if not _creating_lobby:
		return
	_creating_lobby = false
	if result != SteamConstants.LOBBY_CREATED_OK:
		host_failed.emit("Steam could not create a lobby (code %d)" % result)
		return
	_lobby_id = lobby_id
	steam.call("setLobbyJoinable", lobby_id, true)
	steam.call("setLobbyData", lobby_id, SteamConstants.KEY_LOBBY_TAG, SteamConstants.TAG_VALUE)
	steam.call("setLobbyData", lobby_id, SteamConstants.KEY_PROTO, str(GameConstants.NET_PROTOCOL))
	steam.call("setLobbyData", lobby_id, SteamConstants.KEY_WORLD, str(_host_options.get("world_name", "")))
	steam.call("setLobbyData", lobby_id, SteamConstants.KEY_HOST, str(_host_options.get("host_name", _persona())))
	host_ready.emit(get_join_info())


# --- Join ---------------------------------------------------------------------------------------

## `target`: decimal lobby id or a LobbyCode ("LF-...").
func join(target: String) -> Error:
	if not _ensure_steam():
		join_failed.emit("Steam is not available")
		return ERR_UNAVAILABLE
	var lobby_id := LobbyCode.parse(target)
	if lobby_id <= 0:
		join_failed.emit("Invalid lobby code")
		return ERR_INVALID_PARAMETER
	_connect_signal("lobby_joined", _on_lobby_joined)
	_joining_lobby_id = lobby_id
	_join_deadline_ms = Time.get_ticks_msec() + join_timeout_ms
	steam.call("joinLobby", lobby_id)
	return OK


func _on_lobby_joined(lobby_id: int, _permissions: int, _locked: bool, response: int) -> void:
	if _joining_lobby_id == 0 or lobby_id != _joining_lobby_id:
		return
	_joining_lobby_id = 0
	if response != SteamConstants.CHAT_ROOM_ENTER_SUCCESS:
		join_failed.emit(_enter_failure_text(response))
		return
	_lobby_id = lobby_id
	if str(steam.call("getLobbyData", lobby_id, SteamConstants.KEY_LOBBY_TAG)) != SteamConstants.TAG_VALUE:
		_abort_join("That lobby is not a Landfall game")
		return
	var proto := str(steam.call("getLobbyData", lobby_id, SteamConstants.KEY_PROTO))
	if proto != str(GameConstants.NET_PROTOCOL):
		_abort_join("Version mismatch (host protocol %s, yours %d). Update the game." % [proto, GameConstants.NET_PROTOCOL])
		return
	var owner_id := int(steam.call("getLobbyOwner", lobby_id))
	if owner_id <= 0 or owner_id == int(steam.call("getSteamID")):
		_abort_join("Could not find the lobby host")
		return
	var p := _make_peer()
	if p == null or not p.has_method("create_client"):
		_abort_join("SteamMultiplayerPeer is not available")
		return
	var err := int(p.call("create_client", owner_id, 0))
	if err != OK:
		_abort_join("Could not connect to host (%s)" % error_string(err))
		return
	peer = p as MultiplayerPeer
	_connected = true
	peer_ready.emit(peer)


func _abort_join(reason: String) -> void:
	if _lobby_id != 0:
		steam.call("leaveLobby", _lobby_id)
		_lobby_id = 0
	join_failed.emit(reason)


static func _enter_failure_text(response: int) -> String:
	match response:
		SteamConstants.CHAT_ROOM_ENTER_FULL:
			return "The lobby is full"
		SteamConstants.CHAT_ROOM_ENTER_NOT_ALLOWED:
			return "You are not allowed to join this lobby"
		SteamConstants.CHAT_ROOM_ENTER_BANNED:
			return "You are banned from this lobby"
	return "Could not join lobby (Steam response %d)" % response


## Only used for the lobby-join timeout; the peer itself is polled by SceneMultiplayer.
func poll() -> void:
	if _joining_lobby_id != 0 and Time.get_ticks_msec() > _join_deadline_ms:
		_joining_lobby_id = 0
		join_failed.emit("Timed out joining the Steam lobby")


# --- Invites / browser / close ------------------------------------------------------------------

func invite_friends() -> void:
	if _lobby_id != 0 and _ensure_steam():
		steam.call("activateGameOverlayInviteDialog", _lobby_id)


## Search public Landfall lobbies; results arrive via `lobbies_found`.
func find_lobbies() -> Error:
	if not _ensure_steam():
		return ERR_UNAVAILABLE
	_connect_signal("lobby_match_list", _on_lobby_match_list)
	steam.call("addRequestLobbyListStringFilter", SteamConstants.KEY_LOBBY_TAG, SteamConstants.TAG_VALUE, SteamConstants.LOBBY_COMPARISON_EQUAL)
	steam.call("addRequestLobbyListStringFilter", SteamConstants.KEY_PROTO, str(GameConstants.NET_PROTOCOL), SteamConstants.LOBBY_COMPARISON_EQUAL)
	steam.call("addRequestLobbyListDistanceFilter", SteamConstants.LOBBY_DISTANCE_WORLDWIDE)
	steam.call("requestLobbyList")
	return OK


func _on_lobby_match_list(lobbies: Array) -> void:
	var out: Array = []
	for l: Variant in lobbies:
		var id := int(l)
		out.append({
			"lobby_id": id,
			"code": LobbyCode.encode(id),
			"world_name": str(steam.call("getLobbyData", id, SteamConstants.KEY_WORLD)),
			"host_name": str(steam.call("getLobbyData", id, SteamConstants.KEY_HOST)),
			"members": int(steam.call("getNumLobbyMembers", id)),
			"max_members": int(steam.call("getLobbyMemberLimit", id)),
		})
	lobbies_found.emit(out)


func close() -> void:
	_joining_lobby_id = 0
	_creating_lobby = false
	if steam != null and is_instance_valid(steam):
		if _lobby_id != 0:
			steam.call("leaveLobby", _lobby_id)
		for sig: String in ["lobby_created", "lobby_joined", "lobby_match_list"]:
			_disconnect_signal(sig)
	_lobby_id = 0
	_hosting = false
	_connected = false
	super.close()


# --- Helpers ------------------------------------------------------------------------------------

func _ensure_steam() -> bool:
	if steam == null:
		steam = Platform.get_steam()
	return steam != null


func _make_peer() -> Object:
	if peer_factory.is_valid():
		return peer_factory.call() as Object
	if ClassDB.class_exists(SteamConstants.PEER_CLASS):
		return ClassDB.instantiate(SteamConstants.PEER_CLASS) as Object
	return null


func _persona() -> String:
	return str(steam.call("getPersonaName")) if steam.has_method("getPersonaName") else ""


func _connect_signal(sig: String, handler: Callable) -> void:
	if steam.has_signal(sig) and not steam.is_connected(sig, handler):
		steam.connect(sig, handler)


func _disconnect_signal(sig: String) -> void:
	if not steam.has_signal(sig):
		return
	for c: Dictionary in steam.get_signal_connection_list(sig):
		if (c["callable"] as Callable).get_object() == self:
			steam.disconnect(sig, c["callable"])
