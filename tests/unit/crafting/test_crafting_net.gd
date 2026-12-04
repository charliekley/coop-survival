extends NetTest
## Multiplayer: crafting, per-player unlocks via scanning, log collection, persistence.

const HOST_KEY := "local:host"
const CLIENT_KEY := "local:client"


func _move_client(host: Session, client: Session, pos: Vector3) -> void:
	client.world.players.get_local_player().teleport(pos)
	await eventually(func() -> bool:
		var p := host.world.players.get_player_by_key(CLIENT_KEY)
		return p != null and p.global_position.distance_to(pos) < 1.0)


func test_client_crafts_rope() -> void:
	var host := await start_host()
	var client := await join_client(host, CLIENT_KEY)
	host.world.inventory.server_give(CLIENT_KEY, "plant_fiber", 3)
	await eventually(func() -> bool:
		return client.world.inventory.get_local_inventory().count_of("plant_fiber") == 3)
	assert_eq(client.world.crafting.check_craft(CLIENT_KEY, "rope"), "", "client-side check passes")
	var finished := [false]
	client.world.crafting.craft_finished.connect(func(_k: String, r: String) -> void: finished[0] = r == "rope")
	client.world.crafting.request_craft("rope")
	assert_true(await eventually(func() -> bool: return finished[0], 6.0), "client got craft_finished")
	var inv := client.world.inventory.get_local_inventory()
	assert_true(await eventually(func() -> bool: return inv.count_of("rope") == 1))
	assert_eq(inv.count_of("plant_fiber"), 0)


func test_client_cannot_craft_locked_recipe() -> void:
	var host := await start_host()
	var client := await join_client(host, CLIENT_KEY)
	host.world.inventory.server_give(CLIENT_KEY, "metal_plate", 2)
	host.world.inventory.server_give(CLIENT_KEY, "resin", 1)
	var reasons: Array[String] = []
	client.world.crafting.craft_failed.connect(func(_k: String, _r: String, why: String) -> void: reasons.append(why))
	assert_eq(client.world.crafting.check_craft(CLIENT_KEY, "o2_tank", "fabricator"), "Recipe locked")
	client.world.crafting.request_craft("o2_tank", 0)
	assert_true(await eventually(func() -> bool: return reasons.size() == 1))
	assert_eq(host.world.crafting.get_queue(CLIENT_KEY).size(), 0)
	assert_eq(host.world.inventory.get_player_inventory(CLIENT_KEY).count_of("metal_plate"), 2)


func test_scanning_unlocks_for_that_client_only() -> void:
	var host := await start_host()
	var client := await join_client(host, CLIENT_KEY)
	var tanks: Array[String] = ["crash_tank_0", "crash_tank_1"]
	for key: String in tanks:
		await _move_client(host, client, client.world.unlocks.scannable_instances[key]["pos"])
		client.world.unlocks.request_scan("tank_fragment", key)
		await eventually(func() -> bool: return host.world.unlocks.has_scanned_instance(CLIENT_KEY, key))
	assert_true(host.world.unlocks.is_blueprint_unlocked(CLIENT_KEY, "bp_o2_tank"))
	assert_false(host.world.unlocks.is_blueprint_unlocked(HOST_KEY, "bp_o2_tank"), "host did not scan")
	assert_true(await eventually(func() -> bool:
		return client.world.unlocks.is_blueprint_unlocked(CLIENT_KEY, "bp_o2_tank")), "client mirror updated")
	assert_true(client.world.unlocks.get_blueprint_status(CLIENT_KEY, "bp_o2_tank")["unlocked"])
	assert_true(client.world.crafting.check_craft(CLIENT_KEY, "o2_tank", "fabricator") != "Recipe locked")


func test_log_pickup_collection_and_scan_log() -> void:
	var host := await start_host()
	var client := await join_client(host, CLIENT_KEY)
	await _move_client(host, client, client.world.story.pickup_positions["log_nav_pull"])
	client.world.story.request_collect_log("log_nav_pull")
	assert_true(await eventually(func() -> bool: return client.world.story.has_log(CLIENT_KEY, "log_nav_pull")))
	assert_true(host.world.story.has_log(CLIENT_KEY, "log_nav_pull"))
	assert_false(host.world.story.has_log(HOST_KEY, "log_nav_pull"))


func test_unlocks_and_logs_survive_save_and_rejoin() -> void:
	var host := await start_host()
	var client := await join_client(host, CLIENT_KEY)
	host.world.unlocks.server_register_scan(CLIENT_KEY, "crashed_fabricator", "crash_fabricator_0")
	host.world.story.server_grant_log(CLIENT_KEY, "log_captain_final")
	host.world.inventory.server_give(CLIENT_KEY, "plant_fiber", 6)
	host.world.crafting.server_enqueue(CLIENT_KEY, "rope", "hand")
	assert_eq(host.world.save_service.save_now(), OK)
	host.shutdown(false)
	client.shutdown(false)
	await wait_physics_frames(5)
	var host2 := await start_host({"new": false})
	var client2 := await join_client(host2, CLIENT_KEY)
	assert_true(host2.world.unlocks.is_blueprint_unlocked(CLIENT_KEY, "bp_fabricator"))
	assert_true(await eventually(func() -> bool:
		return client2.world.unlocks.is_blueprint_unlocked(CLIENT_KEY, "bp_fabricator")), "client mirror restored")
	assert_true(await eventually(func() -> bool:
		return client2.world.story.has_log(CLIENT_KEY, "log_captain_final")), "log restored on client")
	assert_true(await eventually(func() -> bool:
		return client2.world.crafting.get_queue(CLIENT_KEY).size() + client2.world.inventory.get_local_inventory().count_of("rope") >= 1), "queued craft kept")
