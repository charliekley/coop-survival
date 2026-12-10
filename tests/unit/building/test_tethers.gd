extends NetTest
## Oxygen tethers: pure network rules, then host + client agreeing on air from a tether chain.

const CLIENT_KEY: String = "local:client"


func test_network_links_from_pod_and_chains() -> void:
	var n := TetherNetwork.new()
	n.link_range = 10.0
	n.pod_link_range = 12.0
	n.air_radius = 5.0
	n.pod_position = Vector3.ZERO
	n.tethers = {1: Vector3(11, 0, 0), 2: Vector3(20, 0, 0), 3: Vector3(60, 0, 0)}
	n.recompute()
	assert_true(n.is_active(1), "first tether links to the pod")
	assert_true(n.is_active(2), "second tether chains off the first")
	assert_false(n.is_active(3), "far tether has no link")
	assert_true(n.is_in_air(Vector3(23, 0, 0)), "air near a linked tether")
	assert_false(n.is_in_air(Vector3(61, 0, 0)), "no air near an unlinked tether")


func test_network_links_to_base_anchor() -> void:
	var n := TetherNetwork.new()
	n.link_range = 10.0
	n.anchors.append(Vector3(100, 0, 0))
	n.tethers = {7: Vector3(108, 0, 0)}
	n.recompute()
	assert_true(n.is_active(7), "tether links to a foundation")
	n.anchors.clear()
	n.recompute()
	assert_false(n.is_active(7), "and unlinks when the base is gone")


func _place_tether(host: Session, pos: Vector3) -> int:
	var y := host.world.get_height(pos.x, pos.z)
	return host.world.building.server_place("o2_tether", Transform3D(Basis.IDENTITY, Vector3(pos.x, y, pos.z)), CLIENT_KEY)


func test_tether_chain_gives_air_on_host_and_client() -> void:
	var host := await start_host()
	var client := await join_client(host, CLIENT_KEY)
	var pod := host.world.environment.get_poi("pod")
	var dir := Vector3(1, 0, 0)
	var cfg := host.world.building.config
	var step := cfg.tether_link_range * 0.9
	var far := pod + dir * (step * 4.0)
	far.y = host.world.get_height(far.x, far.z) + 1.0
	assert_false(host.world.is_breathable(far), "no air out there before tethers")
	var ids: Array[int] = []
	for i in range(1, 5):
		ids.append(_place_tether(host, pod + dir * (step * float(i))))
	for id: int in ids:
		assert_ne(id, 0, "tether placed")
	assert_true(host.world.is_breathable(far), "host: air at the end of the chain")
	assert_true(await eventually(func() -> bool: return client.world.is_breathable(far), 5.0),
		"client: air at the end of the chain")
	# Cut the chain near the pod: everything beyond it loses air on both peers.
	host.world.building.server_remove(ids[0])
	assert_true(await eventually(func() -> bool:
		return not host.world.is_breathable(far) and not client.world.is_breathable(far), 5.0),
		"air gone after the first link is removed")


func test_player_can_place_a_tether_on_open_ground() -> void:
	var host := await start_host()
	var client := await join_client(host, CLIENT_KEY)
	host.world.inventory.server_give(CLIENT_KEY, "build_tool", 1)
	host.world.inventory.server_give(CLIENT_KEY, "scrap_metal", 2)
	host.world.inventory.server_give(CLIENT_KEY, "plant_fiber", 2)
	var pod := host.world.environment.get_poi("pod")
	var spot := pod + Vector3(9, 0, 0)
	var stand := spot + Vector3(0, 0, 3)
	host.world.players.server_teleport(CLIENT_KEY, Vector3(stand.x, host.world.get_height(stand.x, stand.z) + 1.0, stand.z))
	await eventually(func() -> bool:
		var p := host.world.players.get_player_by_key(CLIENT_KEY)
		return p != null and p.global_position.distance_to(stand) < 2.5)
	await wait_physics_frames(3)
	var xform := client.world.building.snap_transform("o2_tether",
		Transform3D(Basis.IDENTITY, Vector3(spot.x, host.world.get_height(spot.x, spot.z), spot.z)))
	assert_eq(host.world.building.check_place(CLIENT_KEY, "o2_tether", xform), "", "tether placeable on terrain")
	client.world.building.request_place("o2_tether", xform)
	assert_true(await eventually(func() -> bool: return host.world.building.get_pieces().values().has("o2_tether"), 5.0),
		"client placed a tether")
