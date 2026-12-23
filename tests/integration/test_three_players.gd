extends NetTest
## Three people in one world (host + two clients): building, pings and deaths reach everyone.

const A_KEY := "local:alice"
const B_KEY := "local:bob"


func test_three_players_stay_in_sync() -> void:
	var host := await start_host()
	var a := await join_client(host, A_KEY)
	var b := await join_client(host, B_KEY)
	assert_eq(host.players.size(), 3, "host sees 3 players")
	assert_true(await eventually(func() -> bool: return a.players.size() == 3 and b.players.size() == 3), "everyone sees everyone")
	# A piece placed by the host appears for both clients.
	var pos := host.world.environment.get_spawn_point() + Vector3(10, 0, 10)
	pos.y = host.world.get_height(pos.x, pos.z)
	var id := host.world.building.server_place("foundation", Transform3D(Basis(), pos), "local:host")
	assert_gt(id, 0)
	assert_true(await eventually(func() -> bool:
		return a.world.building.get_piece_node(id) != null and b.world.building.get_piece_node(id) != null), "both clients see the piece")
	# Alice pings; Bob sees it.
	var alice := a.world.players.get_local_player()
	a.world.players.request_ping(alice.global_position + Vector3(3, 0, 0))
	assert_true(await eventually(func() -> bool: return b.world.players.get_active_pings().size() == 1), "Bob sees Alice's ping")
	assert_eq(str(b.world.players.get_active_pings()[0]["key"]), A_KEY)
	# Bob dies; Alice hears about it.
	var heard: Array[String] = []
	a.world.survival.anyone_died.connect(func(k: String, _c: String) -> void: heard.append(k))
	host.world.survival.server_damage(B_KEY, 1000.0, "creature")
	assert_true(await eventually(func() -> bool: return heard == [B_KEY]), "Alice is told Bob died")
	# Bob leaves; the others notice.
	b.shutdown(true)
	assert_true(await eventually(func() -> bool: return host.players.size() == 2 and a.players.size() == 2), "Bob's departure is seen")
