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
