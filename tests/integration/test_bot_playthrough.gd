extends NetTest
## Headless "bot playthrough": host + client over localhost ENet. The CLIENT player does the whole
## vertical-slice loop through the same request_* APIs the UI uses:
##   gather -> craft -> scan (unlock) -> build -> power a machine chain -> machine produces output
##   -> host saves -> host restarts from the save -> client rejoins -> everything is restored.
## Shortcuts (documented): survival drain and creatures are paused so the bot can't die, and some bulk
## materials are granted with server_give instead of mining hundreds of nodes.

const CLIENT_KEY := "local:bot_client"


func _freeze_hazards(host: Session) -> void:
	host.world.survival.time_scale = 0.0
	host.world.creatures.ai_enabled = false
	host.world.time_service.paused = true
	host.world.time_service.set_time(0.5)


## Teleport the client's avatar and wait until the host sees it there (position is client-owned).
func _go(host: Session, client: Session, pos: Vector3) -> void:
	var cp := client.world.get_local_player()
	var target := Vector3(pos.x, host.world.get_height(pos.x, pos.z) + 1.0, pos.z)
	cp.teleport(target)
	await eventually(func() -> bool:
		var hp := host.world.players.get_player_by_key(CLIENT_KEY)
		return hp != null and hp.global_position.distance_to(target) < 1.5, 5.0, "host sees bot at target")


func _count(client: Session, item_id: String) -> int:
	var inv := client.world.inventory.get_local_inventory()
	return inv.count_of(item_id) if inv else 0


func _nearest_node(s: Session, def_id: String, near: Vector3) -> int:
	var best := 0
	var best_d := INF
	for id: int in s.world.gathering.get_node_ids():
		var def := s.world.gathering.get_node_def(id)
		if def == null or def.id != def_id or not s.world.gathering.is_node_alive(id):
			continue
		var d := s.world.gathering.get_node_position(id).distance_to(near)
		if d < best_d:
			best_d = d
			best = id
	return best


## Hit a node from the client until it breaks (or give up). Returns true if the item count increased.
func _harvest(host: Session, client: Session, def_id: String, item_id: String, tool: String = "") -> bool:
	var id := _nearest_node(client, def_id, host.world.environment.get_poi("crash_site"))
	if id == 0:
		return false
	var pos := client.world.gathering.get_node_position(id)
	await _go(host, client, pos + Vector3(1.5, 0, 0))
	var before := _count(client, item_id)
	for i in 30:
		client.world.gathering.request_hit(id, tool)
		await wait_seconds(0.15)
		if _count(client, item_id) > before:
			return true
	return false


func _place(host: Session, client: Session, piece_id: String, pos: Vector3) -> int:
	await _go(host, client, pos + Vector3(0, 0, 3.5))
	var y := host.world.get_height(pos.x, pos.z)
	var xform := Transform3D(Basis.IDENTITY, Vector3(pos.x, y, pos.z))
	xform = client.world.building.snap_transform(piece_id, xform)
	var reason := host.world.building.check_place(CLIENT_KEY, piece_id, xform)
	assert_eq(reason, "", "%s placeable" % piece_id)
	var before := host.world.building.get_pieces().keys()
	client.world.building.request_place(piece_id, xform)
	var placed := [0]
	await eventually(func() -> bool:
		for id: int in host.world.building.get_pieces():
			if not before.has(id) and host.world.building.get_pieces()[id] == piece_id:
				placed[0] = id
				return true
		return false, 5.0, "%s placed" % piece_id)
	return placed[0]


func _scan(host: Session, client: Session, scannable_id: String, instance_key: String) -> void:
	var inst: Dictionary = host.world.unlocks.scannable_instances.get(instance_key, {})
	assert_false(inst.is_empty(), "scan instance %s exists" % instance_key)
	await _go(host, client, (inst["pos"] as Vector3) + Vector3(2, 0, 0))
	client.world.unlocks.request_scan(scannable_id, instance_key)
	await eventually(func() -> bool: return client.world.unlocks.has_scanned_instance(CLIENT_KEY, instance_key), 5.0)


func test_full_loop_survives_save_and_reload() -> void:
	var host := await start_host({"world_name": "bot_world", "seed": 4242})
	_freeze_hazards(host)
	var client := await join_client(host, CLIENT_KEY)
	var bp := client.world.unlocks

	# 1. Gather by hand: plant fiber and crash debris (scrap metal).
	assert_true(await _harvest(host, client, "fiber_plant", "plant_fiber"), "gathered fiber")
	assert_true(await _harvest(host, client, "crash_debris", "scrap_metal"), "salvaged scrap")

	# No starter scanner. Build it with just the first two real harvests.
	assert_eq(_count(client, "scanner"), 0)
	var pod: int = host.world.building.get_pod_fixtures()["pod_workbench"]
	await _go(host, client, host.world.environment.get_spawn_point())
	client.world.crafting.request_craft("scanner", pod)
	assert_true(await eventually(func() -> bool: return _count(client, "scanner") == 1, 7.0))
	# 2. Craft rope from gathered fiber (hand recipe, timed queue on the server).
	host.world.inventory.server_give(CLIENT_KEY, "plant_fiber", 6)  # top-up: 3 per rope
	client.world.crafting.request_craft("rope")
	assert_true(await eventually(func() -> bool: return _count(client, "rope") >= 1, 6.0), "crafted rope")

	# 3. Craft a pickaxe and a builder (bulk scrap/stone granted: bot shortcut).
	host.world.inventory.server_give(CLIENT_KEY, "scrap_metal", 40)
	host.world.inventory.server_give(CLIENT_KEY, "stone", 40)
	host.world.inventory.server_give(CLIENT_KEY, "plant_fiber", 12)
	for r: String in ["rope", "rope", "rope"]:
		client.world.crafting.request_craft(r)
	# Inputs are taken when a craft is queued, so wait for the ropes before queueing the tools.
	assert_true(await eventually(func() -> bool: return _count(client, "rope") >= 4, 10.0), "crafted ropes")
	for r: String in ["pickaxe", "build_tool"]:
		client.world.crafting.request_craft(r, pod)
	assert_true(await eventually(func() -> bool: return _count(client, "pickaxe") >= 1 and _count(client, "build_tool") >= 1, 15.0), "crafted tools")

	# 4. Scan to unlock: 2 tank fragments, solar wreck, 2 extractor fragments, the crashed fabricator.
	await _scan(host, client, "tank_fragment", "crash_tank_0")
	await _scan(host, client, "tank_fragment", "crash_tank_1")
	await _scan(host, client, "solar_array_wreck", "crash_solar_0")
	await _scan(host, client, "extractor_fragment", "crash_extractor_0")
	await _scan(host, client, "extractor_fragment", "crash_extractor_1")
	await _scan(host, client, "crashed_fabricator", "crash_fabricator_0")
	for b: String in ["bp_o2_tank", "bp_power", "bp_automation", "bp_fabricator"]:
		assert_true(bp.is_blueprint_unlocked(CLIENT_KEY, b), "client unlocked %s" % b)
	assert_false(host.world.unlocks.is_blueprint_unlocked("local:host", "bp_power"), "unlocks are per player")

	# 5. Build: a foundation and a wall near the crash site, one cell clear of the wreck's rooms.
	var base := host.world.environment.get_poi("crash_site") + Vector3(-20, 0, -2)
	var foundation := await _place(host, client, "foundation", base)
	assert_ne(foundation, 0, "foundation placed")

	# 6. Power + automation next to a copper vein: extractor -> smelter -> storage, solar powered.
	host.world.power.auto_tick = false
	host.world.inventory.server_give(CLIENT_KEY, "metal_plate", 20)
	host.world.inventory.server_give(CLIENT_KEY, "copper_wire", 10)
	var vein := _nearest_node(host, "copper_vein", host.world.environment.get_poi("crash_site"))
	assert_ne(vein, 0, "a copper vein exists")
	var v := host.world.gathering.get_node_position(vein)
	var extractor := await _place(host, client, "auto_extractor", v + Vector3(3, 0, 0))
	var smelter := await _place(host, client, "smelter", v + Vector3(6.5, 0, 0))
	var storage := await _place(host, client, "storage_crate", v + Vector3(9.5, 0, 0))
	var solar := await _place(host, client, "solar_panel", v + Vector3(6.5, 0, 3.5))
	for id: int in [extractor, smelter, storage, solar]:
		assert_ne(id, 0, "machine placed")
	# The bot walks away: machines keep running on the server.
	await _go(host, client, host.world.environment.get_spawn_point())
	PowerTestHelper.advance(host.world, 240.0, 0.5)
	var storage_inv := host.world.inventory.get_inventory(InventoryService.container_inv_id(storage))
	assert_not_null(storage_inv, "storage inventory")
	var ingots := storage_inv.count_of("copper_ingot") if storage_inv else 0
	assert_gt(ingots, 0, "automation produced copper ingots into storage")
	var smelter_node := host.world.power.get_machine(smelter)
	assert_true(smelter_node != null and smelter_node.powered, "smelter powered")

	# 7. Host saves; remember what should come back.
	var cp := client.world.get_local_player()
	var client_pos := cp.global_position
	var client_counts := client.world.inventory.get_local_inventory().to_counts()
	var pieces_before := host.world.building.get_pieces().size()
	var time_before := host.world.time_service.get_time_of_day()
	assert_eq(host.world.save_service.save_now(), OK, "saved")
	host.shutdown(false)
	await wait_physics_frames(5)

	# 8. Restart from the save, client rejoins.
	var host2 := await start_host({"world_name": "bot_world", "new": false})
	_freeze_hazards(host2)
	assert_eq(int(host2.world.info.get("seed")), 4242, "seed restored")
	var client2 := await join_client(host2, CLIENT_KEY)
	var inv2 := client2.world.inventory.get_local_inventory()
	for item: String in ["pickaxe", "build_tool", "metal_plate"]:
		assert_eq(inv2.count_of(item), int(client_counts.get(item, 0)), "%s restored" % item)
	assert_true(client2.world.unlocks.is_blueprint_unlocked(CLIENT_KEY, "bp_automation"), "client unlocks restored")
	var p2 := client2.world.get_local_player()
	assert_almost_eq(p2.global_position.distance_to(client_pos), 0.0, 2.0, "client position restored")
	assert_eq(host2.world.building.get_pieces().size(), pieces_before, "pieces restored")
	assert_true(await eventually(func() -> bool: return client2.world.building.get_piece_node(smelter) != null, 5.0), "client sees restored smelter")
	var storage2 := host2.world.inventory.get_inventory(InventoryService.container_inv_id(storage))
	assert_eq(storage2.count_of("copper_ingot") if storage2 else -1, ingots, "storage contents restored")
	assert_almost_eq(host2.world.time_service.get_time_of_day(), time_before, 0.01, "time of day restored")
	# The chain keeps running after load.
	host2.world.power.auto_tick = false
	PowerTestHelper.advance(host2.world, 60.0, 0.5)
	assert_gt(storage2.count_of("copper_ingot"), ingots, "chain resumes after reload")
