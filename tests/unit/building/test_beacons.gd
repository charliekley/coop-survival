extends NetTest
## Beacons and compass data: a client-built beacon is listed (with its owner) on every peer, and
## death backpacks are visible to everyone for the compass.

const CLIENT_KEY: String = "local:client"


func test_beacon_listed_with_owner_on_both_peers() -> void:
	var host := await start_host()
	var client := await join_client(host, CLIENT_KEY)
	var pod := host.world.environment.get_poi("pod")
	var pos := pod + Vector3(20, 0, 0)
	pos.y = host.world.get_height(pos.x, pos.z)
	var id := host.world.building.server_place("beacon", Transform3D(Basis.IDENTITY, pos), CLIENT_KEY)
	assert_ne(id, 0, "beacon placed")
	assert_true(await eventually(func() -> bool:
		return client.world.building.get_pieces_of("beacon").size() == 1, 5.0), "client sees the beacon")
	var b: Dictionary = client.world.building.get_pieces_of("beacon")[0]
	assert_eq(str(b["owner"]), CLIENT_KEY, "owner replicated")
	assert_almost_eq((b["pos"] as Vector3).distance_to(pos), 0.0, 0.1)


func test_backpack_positions_replicate() -> void:
	var host := await start_host()
	var client := await join_client(host, CLIENT_KEY)
	host.world.inventory.server_give(CLIENT_KEY, "stone", 3)
	host.world.survival.server_damage(CLIENT_KEY, 1000.0, "test")
	assert_true(await eventually(func() -> bool:
		return client.world.survival.get_backpack_positions().size() == 1 \
			and host.world.survival.get_backpack_positions().size() == 1, 5.0), "both peers see the backpack")


func test_beacon_uses_owner_suit_colour_and_follows_changes() -> void:
	var host := await start_host()
	var client := await join_client(host, CLIENT_KEY)
	var pos := host.world.environment.get_poi("pod") + Vector3(20, 0, 0)
	pos.y = host.world.get_height(pos.x, pos.z)
	var id := host.world.building.server_place("beacon", Transform3D(Basis.IDENTITY, pos), CLIENT_KEY)
	assert_true(await eventually(func() -> bool:
		return client.world.building.get_piece_node(id) != null, 5.0), "client has the beacon node")
	var chosen: String = "purple"
	assert_true(host.world.players.server_set_suit_color(CLIENT_KEY, chosen))
	var want := SuitPalette.color(chosen)
	for s: Session in [host, client]:
		assert_true(await eventually(func() -> bool:
			var b := s.world.building.get_piece_node(id) as BeaconPiece
			return b != null and b.get_color().is_equal_approx(want), 5.0), "beacon recoloured on every peer")
	var late := await join_client(host, "local:late")
	assert_true(await eventually(func() -> bool:
		var b := late.world.building.get_piece_node(id) as BeaconPiece
		return b != null and b.get_color().is_equal_approx(want), 5.0), "late joiner sees the owner's colour")
