extends NetTest
## Small things standing on or growing under built floors.


func test_posts_have_a_footprint_that_starts_at_the_ground() -> void:
	var host := await start_host()
	for id: String in ["glow_lamp", host.world.building.config.beacon_piece_id, host.world.building.config.tether_piece_id]:
		var b: AABB = host.world.building._get_bounds(id)
		assert_almost_eq(b.position.y, 0.0, 0.001, id + " does not reach into the floor")
		assert_lt(b.size.x, 0.6, id + " is slim")
		assert_gt(b.size.y, 0.5, id)


func test_lamp_can_stand_on_a_foundation() -> void:
	var host := await start_host()
	var w := host.world
	var key := w.local_player_key()
	for bp: String in Content.blueprints:
		w.unlocks.server_unlock(key, bp)
	for item: String in ["build_tool", "glow_crystal", "iron_ingot", "scrap_metal", "stone", "copper_wire", "metal_plate"]:
		w.inventory.server_give(key, item, 20 if item != "build_tool" else 1)
	var spot := Vector3(60, 0, 60)
	spot.y = w.get_height(spot.x, spot.z) + 0.6
	w.building.server_place("foundation", Transform3D(Basis.IDENTITY, spot), key)
	w.get_local_player().teleport(spot + Vector3(0, 1.0, 3.0))
	await wait_physics_frames(4)
	var hit := w.get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(spot + Vector3.UP * 4.0, spot + Vector3.DOWN * 4.0, 4))
	assert_false(hit.is_empty(), "the foundation is solid")
	var reason: String = w.building.check_place(key, "glow_lamp", Transform3D(Basis.IDENTITY, hit["position"]))
	assert_eq(reason, "", "lamp fits on the floor")


func test_plants_hide_under_a_floor_and_return() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var w := host.world
	var id := 0
	for n: int in w.gathering.get_node_ids():
		if w.gathering.get_node_def(n).tool_kind != "pickaxe" and w.gathering.get_node_position(n).length() > 40.0:
			id = n
			break
	assert_gt(id, 0)
	var at := w.gathering.get_node_position(id)
	var floor_id := w.building.server_place("foundation", Transform3D(Basis.IDENTITY, at + Vector3.UP * 0.3), w.local_player_key())
	assert_true(w.building.is_floored(at))
	for peer: World in [w, client.world]:
		assert_true(await eventually(func() -> bool: return peer.gathering.get_node_visual(id).covered, 5.0), "hidden")
		assert_false(peer.gathering.get_node_visual(id).visible)
	w.building.server_remove(floor_id)
	for peer: World in [w, client.world]:
		assert_true(await eventually(func() -> bool: return not peer.gathering.get_node_visual(id).covered, 5.0), "back again")
