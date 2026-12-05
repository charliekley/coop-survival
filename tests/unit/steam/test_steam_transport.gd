extends GutTest

const LOBBY := 109775241000000001
var steam: FakeSteam
var t: SteamTransport
var peers: Array[FakeSteamPeer] = []


func before_each() -> void:
	steam = FakeSteam.new()
	peers.clear()
	t = SteamTransport.new()
	t.steam = steam
	t.peer_factory = func() -> Object:
		var p := FakeSteamPeer.new()
		peers.append(p)
		return p


func after_each() -> void:
	t.close()


func test_host_creates_lobby_with_metadata() -> void:
	var infos: Array[String] = []
	t.host_ready.connect(func(i: String) -> void: infos.append(i))
	assert_eq(t.host({"max_players": 3, "world_name": "Crash Site", "lobby_public": false}), OK)
	assert_not_null(t.peer, "peer set immediately")
	assert_eq(peers[0].hosted_port, 0)
	assert_eq(steam.find_call("createLobby"), ["createLobby", SteamConstants.LOBBY_TYPE_FRIENDS_ONLY, 3])
	var data: Dictionary = steam.lobby_data[LOBBY]
	assert_eq(data[SteamConstants.KEY_LOBBY_TAG], "1")
	assert_eq(data[SteamConstants.KEY_PROTO], str(GameConstants.NET_PROTOCOL))
	assert_eq(data[SteamConstants.KEY_WORLD], "Crash Site")
	assert_eq(data[SteamConstants.KEY_HOST], "Alice")
	assert_eq(infos.size(), 1)
	assert_eq(LobbyCode.decode(infos[0]), LOBBY)
	assert_eq(t.get_join_info(), infos[0])


func test_host_public_lobby_type() -> void:
	t.host({"max_players": 2, "lobby_public": true})
	assert_eq(steam.find_call("createLobby")[1], SteamConstants.LOBBY_TYPE_PUBLIC)


func test_host_lobby_failure() -> void:
	steam.auto_respond = false
	var reasons: Array[String] = []
	t.host_failed.connect(func(r: String) -> void: reasons.append(r))
	t.host({"max_players": 2})
	steam.lobby_created.emit(2, 0)
	assert_eq(reasons.size(), 1)


func test_host_without_peer_class_fails() -> void:
	t.peer_factory = Callable()
	if ClassDB.class_exists("SteamMultiplayerPeer"):
		pass_test("addon installed")
		return
	assert_eq(t.host({}), ERR_UNAVAILABLE)


func test_join_by_code_connects_to_owner() -> void:
	var got: Array[MultiplayerPeer] = []
	t.peer_ready.connect(func(p: MultiplayerPeer) -> void: got.append(p))
	steam.lobby_data[LOBBY] = {SteamConstants.KEY_LOBBY_TAG: "1", SteamConstants.KEY_PROTO: str(GameConstants.NET_PROTOCOL)}
	assert_eq(t.join(LobbyCode.encode(LOBBY)), OK)
	assert_eq(steam.find_call("joinLobby"), ["joinLobby", LOBBY])
	assert_eq(got.size(), 1)
	assert_eq(peers[0].client_target, steam.lobby_owner)
	assert_eq(t.peer, got[0])


func test_join_by_decimal_id() -> void:
	steam.lobby_data[LOBBY] = {SteamConstants.KEY_LOBBY_TAG: "1", SteamConstants.KEY_PROTO: str(GameConstants.NET_PROTOCOL)}
	t.join(str(LOBBY))
	assert_eq(steam.find_call("joinLobby")[1], LOBBY)


func test_protocol_mismatch_fails_and_leaves() -> void:
	var reasons: Array[String] = []
	t.join_failed.connect(func(r: String) -> void: reasons.append(r))
	steam.lobby_data[LOBBY] = {SteamConstants.KEY_LOBBY_TAG: "1", SteamConstants.KEY_PROTO: str(GameConstants.NET_PROTOCOL + 1)}
	t.join(str(LOBBY))
	assert_eq(reasons.size(), 1)
	assert_string_contains(reasons[0], "Version mismatch")
	assert_eq(steam.find_call("leaveLobby"), ["leaveLobby", LOBBY])
	assert_null(t.peer)


func test_join_foreign_lobby_rejected() -> void:
	var reasons: Array[String] = []
	t.join_failed.connect(func(r: String) -> void: reasons.append(r))
	steam.lobby_data[LOBBY] = {}
	t.join(str(LOBBY))
	assert_eq(reasons.size(), 1)


func test_join_response_failure() -> void:
	var reasons: Array[String] = []
	t.join_failed.connect(func(r: String) -> void: reasons.append(r))
	steam.join_response = SteamConstants.CHAT_ROOM_ENTER_FULL
	t.join(str(LOBBY))
	assert_eq(reasons, ["The lobby is full"])


func test_join_bad_code() -> void:
	var reasons: Array[String] = []
	t.join_failed.connect(func(r: String) -> void: reasons.append(r))
	assert_ne(t.join("LF-0000000-9"), OK)
	assert_eq(reasons.size(), 1)
	assert_false(steam.call_names().has("joinLobby"))


func test_join_timeout() -> void:
	steam.auto_respond = false
	t.join_timeout_ms = -1
	var reasons: Array[String] = []
	t.join_failed.connect(func(r: String) -> void: reasons.append(r))
	t.join(str(LOBBY))
	t.poll()
	assert_eq(reasons.size(), 1)


func test_invite_and_close() -> void:
	assert_true(t.supports_invites())
	assert_eq(t.get_kind(), "steam")
	t.host({"max_players": 2})
	t.invite_friends()
	assert_eq(steam.find_call("activateGameOverlayInviteDialog")[1], LOBBY)
	t.close()
	assert_eq(steam.find_call("leaveLobby")[1], LOBBY)
	assert_null(t.peer)
	assert_eq(steam.lobby_created.get_connections().size(), 0)


func test_find_lobbies() -> void:
	var res: Array = []
	t.lobbies_found.connect(func(l: Array) -> void: res.append_array(l))
	steam.lobby_data[LOBBY] = {SteamConstants.KEY_WORLD: "W", SteamConstants.KEY_HOST: "H"}
	t.find_lobbies()
	var filters := steam.calls.filter(func(c: Array) -> bool: return c[0] == "addRequestLobbyListStringFilter")
	assert_eq(filters.size(), 2)
	assert_eq(filters[0][1], SteamConstants.KEY_LOBBY_TAG)
	steam.lobby_match_list.emit([LOBBY])
	assert_eq(res.size(), 1)
	assert_eq(res[0]["world_name"], "W")
	assert_eq(res[0]["lobby_id"], LOBBY)
