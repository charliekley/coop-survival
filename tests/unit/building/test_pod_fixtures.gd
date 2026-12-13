extends NetTest
## Multiplayer: the escape pod is the first home. The host fits its fixtures (locker, workbench, bunk)
## once per world; clients see them, can use them, and cannot build or remove them.

const CLIENT_KEY: String = "local:client"


func _move_client(host: Session, client: Session, pos: Vector3) -> void:
	client.world.players.get_local_player().teleport(pos)
	await eventually(func() -> bool:
		var p := host.world.players.get_player_by_key(CLIENT_KEY)
		return p != null and p.global_position.distance_to(pos) < 1.0)
	await wait_physics_frames(3)


func _pod_local(host: Session, world_pos: Vector3) -> Vector3:
	return host.world.environment.get_pod_transform().affine_inverse() * world_pos


func test_spawn_point_is_inside_the_pod() -> void:
	var host := await start_host()
	var cfg: EnvironmentConfig = host.world.environment.config
	var local := _pod_local(host, host.world.environment.get_spawn_point())
	assert_lt(Vector2(local.x, local.z).length(), cfg.pod_inner_radius, "spawn inside the cabin")
	assert_lt(Vector2(local.x, local.z).length(), cfg.pod_air_radius, "spawn inside the pod air")
	assert_almost_eq(local.y, cfg.pod_spawn_lift, 0.01, "spawn on the cabin floor")


func test_client_sees_pod_fixtures_inside_the_pod() -> void:
	var host := await start_host()
	var client := await join_client(host, CLIENT_KEY)
	var fixtures := host.world.building.get_pod_fixtures()
	var cfg: BuildConfig = host.world.building.config
	assert_eq(fixtures.size(), cfg.pod_fixtures.size(), "host fitted every fixture")
	assert_true(await eventually(func() -> bool:
		return client.world.building.get_pod_fixtures() == fixtures), "client sees the same fixtures")
	var env_cfg: EnvironmentConfig = host.world.environment.config
	for piece: String in fixtures:
		var id: int = fixtures[piece]
		assert_not_null(client.world.building.get_piece_node(id), "%s node on client" % piece)
		var local := _pod_local(host, host.world.building.get_piece_transform(id).origin)
		assert_lt(Vector2(local.x, local.z).length(), env_cfg.pod_inner_radius, "%s inside the cabin" % piece)
		assert_almost_eq(local.y, 0.0, 0.01, "%s on the cabin floor" % piece)


func test_pod_fixtures_cannot_be_built_or_removed() -> void:
	var host := await start_host()
	var client := await join_client(host, CLIENT_KEY)
	host.world.inventory.server_give(CLIENT_KEY, "build_tool", 1)
	var fixtures := host.world.building.get_pod_fixtures()
	var locker: int = fixtures["pod_locker"]
	var xform := host.world.building.get_piece_transform(locker)
	await _move_client(host, client, xform.origin + xform.basis.z * 1.0 + Vector3.UP)
	assert_eq(host.world.building.check_place(CLIENT_KEY, "pod_locker", xform), "Can't be built")
	var reasons: Array[String] = []
	client.world.building.placement_rejected.connect(func(r: String) -> void: reasons.append(r))
	client.world.building.request_deconstruct(locker)
	assert_true(await eventually(func() -> bool: return reasons.size() == 1), "client told why")
	assert_eq(reasons[0], "Part of the escape pod")
	assert_true(host.world.building.get_pieces().has(locker), "locker still there")


func test_client_stores_in_locker_crafts_at_workbench_and_sleeps_in_bunk() -> void:
	var host := await start_host()
	var client := await join_client(host, CLIENT_KEY)
	var w := host.world
	var fixtures := w.building.get_pod_fixtures()
	var locker: int = fixtures["pod_locker"]
	var bench: int = fixtures["pod_workbench"]
	var bunk: int = fixtures["pod_bunk"]
	await _move_client(host, client, w.environment.get_spawn_point())
	# Empty the starter kit out of the locker, then deposit fibre into it.
	var locker_inv := w.inventory.get_inventory(InventoryService.container_inv_id(locker))
	locker_inv.clear()
	w.inventory.server_changed(locker_inv.inventory_id)
	w.inventory.server_give(CLIENT_KEY, "plant_fiber", 3)
	await eventually(func() -> bool:
		return client.world.inventory.get_local_inventory().count_of("plant_fiber") == 3)
	var locker_inv_id := InventoryService.container_inv_id(locker)
	client.world.inventory.request_open(locker_inv_id)
	await wait_physics_frames(3)
	var backpack := client.world.inventory.get_local_inventory()
	var slot := -1
	for i in backpack.size():
		if str(backpack.get_slot(i).get("id", "")) == "plant_fiber":
			slot = i
	assert_gt(slot, -1)
	client.world.inventory.request_move(InventoryService.player_inv_id(CLIENT_KEY), slot, locker_inv_id, 0)
	assert_true(await eventually(func() -> bool: return locker_inv.count_of("plant_fiber") == 3), "stored in locker")
	assert_eq(w.inventory.get_player_inventory(CLIENT_KEY).count_of("plant_fiber"), 0)
	client.world.inventory.request_close(locker_inv_id)
	# The workbench crafts from the locker next to it.
	assert_eq(w.crafting.check_craft(CLIENT_KEY, "rope", "pod_fabricator", bench), "", "workbench sees locker stock")
	client.world.crafting.request_craft("rope", bench)
	var inv := client.world.inventory.get_local_inventory()
	assert_true(await eventually(func() -> bool: return inv.count_of("rope") == 1, 6.0), "rope crafted")
	assert_eq(locker_inv.count_of("plant_fiber"), 0, "used the locker's fibre")
	# The bunk is a respawn point (and counts as a cot).
	assert_true(w.time_service.config.is_cot("pod_bunk"))
	client.world.survival.request_set_respawn(bunk)
	assert_true(await eventually(func() -> bool: return w.survival.get_respawn_cot(CLIENT_KEY) == bunk), "respawn set at the bunk")


func test_locker_holds_the_starter_kit_once() -> void:
	var host := await start_host()
	var client := await join_client(host, CLIENT_KEY)
	var w := host.world
	var locker: int = w.building.get_pod_fixtures()["pod_locker"]
	var inv_id := InventoryService.container_inv_id(locker)
	var kit: Dictionary = {}
	for f: Dictionary in w.building.config.pod_fixtures:
		if str(f["piece"]) == "pod_locker":
			kit = f.get("contents", {})
	assert_false(kit.is_empty(), "the locker has a starter kit")
	assert_true(kit.has("water_pouch"), "the kit has water (the drink directive)")
	var locker_inv := w.inventory.get_inventory(inv_id)
	for item_id: String in kit:
		assert_eq(locker_inv.count_of(item_id), int(kit[item_id]), "%s in the locker on a new world" % item_id)
	# A joining player does not add another kit.
	await join_client(host, "local:second")
	await wait_physics_frames(3)
	for item_id: String in kit:
		assert_eq(locker_inv.count_of(item_id), int(kit[item_id]), "%s not duplicated by joins" % item_id)
	# The client sees it when it opens the locker.
	client.world.inventory.request_open(inv_id)
	assert_true(await eventually(func() -> bool:
		var seen := client.world.inventory.get_inventory(inv_id)
		return seen != null and seen.count_of("water_pouch") == int(kit["water_pouch"])), "client sees the kit")
	# Players take most of it; a reload brings back what was saved, not a fresh kit.
	locker_inv.clear()
	locker_inv.add("ration_bar", 1)
	w.inventory.server_changed(inv_id)
	assert_eq(w.save_service.save_now(), OK)
	host.shutdown(false)
	await wait_physics_frames(5)
	var host2 := await start_host({"new": false})
	var w2 := host2.world
	assert_eq(w2.building.get_pod_fixtures()["pod_locker"], locker, "same locker after load")
	var loaded := w2.inventory.get_inventory(inv_id)
	assert_not_null(loaded)
	if loaded != null:
		assert_eq(loaded.count_of("ration_bar"), 1, "saved contents, no second kit")
		assert_eq(loaded.count_of("water_pouch"), 0, "the kit is not restocked on load")
