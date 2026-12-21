extends NetTest
## Gathering over the network: hits, tool rules, depletion, respawn, persistence.

const HOST_KEY := "local:host"
const CLIENT_KEY := "local:client"


func _first_node(g: GatherService, def_id: String) -> int:
	for id in g.get_node_ids():
		if g.get_node_def(id).id == def_id:
			return id
	return 0


func _stand_near(s: Session, key: String, pos: Vector3) -> void:
	var p := s.world.players.get_player_by_key(key)
	p.global_position = pos + Vector3(1.5, 0.5, 0)


func _no_cooldown(host: Session) -> void:
	host.world.gathering.config.min_hit_interval_s = 0.0


func test_nodes_exist_on_both_peers() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var hg := host.world.gathering
	assert_gt(hg.get_node_ids().size(), 250)
	var ok := await eventually(func() -> bool: return client.world.gathering.get_node_ids().size() == hg.get_node_ids().size())
	assert_true(ok, "client received node list")
	var cg := client.world.gathering
	for id in [1, 50, hg.get_node_ids().size()]:
		assert_eq(cg.get_node_position(id), hg.get_node_position(id))
		assert_eq(cg.get_node_def(id).id, hg.get_node_def(id).id)
		assert_not_null(cg.get_node_visual(id))
	var rock := _first_node(hg, "rock")
	var vis := hg.get_node_visual(rock)
	assert_eq(vis.collision_layer & 8, 8, "interactable layer")
	assert_eq(vis.collision_layer & 1, 1, "solid rock also on world layer")
	assert_not_null(vis.get_node_or_null("Interactable"))
	var frond := _first_node(hg, "mender_frond")
	assert_not_null(hg.get_node_visual(frond).get_node_or_null("Scannable"))


func test_client_breaks_node_and_gets_items() -> void:
	var host := await start_host()
	var client := await join_client(host)
	_no_cooldown(host)
	var hg := host.world.gathering
	var id := _first_node(hg, "fiber_plant")
	# Client's own avatar is client-authoritative: move it there.
	var cp := client.world.players.get_local_player()
	cp.global_position = hg.get_node_position(id) + Vector3(1.5, 0.5, 0)
	await eventually(func() -> bool:
		return host.world.players.get_player_by_key(CLIENT_KEY).global_position.distance_to(hg.get_node_position(id)) < 5.0)
	var def := hg.get_node_def(id)
	var before := client.world.inventory.get_local_inventory().count_of("plant_fiber")
	var got := [0]
	client.world.gathering.harvested.connect(func(_k: String, _i: int, drops: Dictionary) -> void: got[0] = int(drops.get("plant_fiber", 0)))
	for i in def.hits_to_break:
		client.world.gathering.request_hit(id, "")
		await wait_physics_frames(3)
	assert_true(await eventually(func() -> bool: return not hg.is_node_alive(id)), "server: depleted")
	assert_true(await eventually(func() -> bool: return not client.world.gathering.is_node_alive(id)), "client sees depleted")
	assert_true(await eventually(func() -> bool:
		return client.world.inventory.get_local_inventory().count_of("plant_fiber") == before + int(def.drops["plant_fiber"])), "drops arrived")
	assert_true(await eventually(func() -> bool: return got[0] > 0), "harvested signal on owning client")
	assert_false(hg.get_node_visual(id).visible)
	assert_eq(hg.get_node_visual(id).collision_layer, 0)


func test_wrong_tool_and_distance_rejected() -> void:
	var host := await start_host({}, HOST_KEY, true)
	var g := host.world.gathering
	var inv := host.world.inventory.get_player_inventory(HOST_KEY)
	inv.add("pickaxe", 1)
	inv.add("survival_knife", 1)
	var rock := _first_node(g, "rock")
	var fiber := _first_node(g, "fiber_plant")
	_stand_near(host, HOST_KEY, g.get_node_position(rock))
	assert_eq(g.check_hit(HOST_KEY, rock, ""), "wrong tool", "hands cannot mine")
	assert_eq(g.check_hit(HOST_KEY, rock, "survival_knife"), "wrong tool")
	assert_eq(g.check_hit(HOST_KEY, rock, "pickaxe"), "")
	assert_eq(g.check_hit(HOST_KEY, rock, "iron_pickaxe_fake"), "item not owned")
	inv.remove("pickaxe", 1)
	assert_eq(g.check_hit(HOST_KEY, rock, "pickaxe"), "item not owned", "must actually hold it")
	inv.add("pickaxe", 1)
	assert_eq(g.check_hit(HOST_KEY, fiber, ""), "too far")
	assert_eq(g.check_hit(HOST_KEY, 999999, ""), "unknown node")
	# A request with the wrong tool changes nothing.
	_no_cooldown(host)
	g.request_hit(rock, "")
	await wait_physics_frames(2)
	assert_true(g.is_node_alive(rock))
	assert_eq(int(g._hits.get(rock, 0)), 0)


func test_knife_doubles_on_flora() -> void:
	var host := await start_host({}, HOST_KEY, true)
	var g := host.world.gathering
	var inv := host.world.inventory.get_player_inventory(HOST_KEY)
	inv.add("survival_knife", 1)
	var id := _first_node(g, "fiber_plant")
	assert_eq(g.get_node_def(id).hits_to_break, 2)
	_stand_near(host, HOST_KEY, g.get_node_position(id))
	_no_cooldown(host)
	g.request_hit(id, "survival_knife")
	await wait_physics_frames(2)
	assert_false(g.is_node_alive(id), "one knife hit breaks a 2-hit plant")


func test_respawn_and_never_respawn() -> void:
	var host := await start_host({}, HOST_KEY, true)
	var g := host.world.gathering
	var plant := _first_node(g, "fiber_plant")
	var debris := _first_node(g, "crash_debris")
	assert_gt(debris, 0)
	g.auto_tick = false
	_stand_near(host, HOST_KEY, g.get_node_position(plant))
	_no_cooldown(host)
	for i in g.get_node_def(plant).hits_to_break:
		g.request_hit(plant, "")
		await wait_physics_frames(1)
	assert_false(g.is_node_alive(plant))
	g.server_tick(10.0)
	assert_false(g.is_node_alive(plant))
	g.server_tick(g.get_node_def(plant).respawn_time)
	assert_true(g.is_node_alive(plant), "respawned")
	assert_true(g.get_node_visual(plant).visible)
	# Debris never respawns.
	var def := g.get_node_def(debris)
	_stand_near(host, HOST_KEY, g.get_node_position(debris))
	for i in def.hits_to_break:
		g.request_hit(debris, "")
		await wait_physics_frames(1)
	assert_false(g.is_node_alive(debris))
	g.server_tick(100000.0)
	assert_false(g.is_node_alive(debris))


func test_respawn_replicates_to_client() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var g := host.world.gathering
	g.auto_tick = false
	var id := _first_node(g, "loose_stones")
	_stand_near(host, HOST_KEY, g.get_node_position(id))
	_no_cooldown(host)
	g.request_hit(id, "")
	await wait_physics_frames(2)
	assert_false(g.is_node_alive(id))
	assert_true(await eventually(func() -> bool: return not client.world.gathering.is_node_alive(id)))
	g.server_tick(10000.0)
	assert_true(await eventually(func() -> bool: return client.world.gathering.is_node_alive(id)), "client sees respawn")


func test_late_joiner_sees_depleted() -> void:
	var host := await start_host()
	var g := host.world.gathering
	g.auto_tick = false
	var id := _first_node(g, "loose_stones")
	_stand_near(host, HOST_KEY, g.get_node_position(id))
	_no_cooldown(host)
	g.request_hit(id, "")
	await wait_physics_frames(2)
	var client := await join_client(host)
	assert_true(await eventually(func() -> bool: return client.world.gathering.get_node_ids().size() > 0))
	assert_true(await eventually(func() -> bool: return not client.world.gathering.is_node_alive(id)))


func test_dropped_pickup_is_picked_up_by_other_player() -> void:
	var host := await start_host()
	var client := await join_client(host)
	host.world.inventory.server_give(HOST_KEY, "copper_ore", 6)
	var hinv := host.world.inventory.get_player_inventory(HOST_KEY)
	var slot := -1
	for i in hinv.size():
		if hinv.get_slot(i).get("id", "") == "copper_ore":
			slot = i
	host.world.inventory.request_drop(InventoryService.player_inv_id(HOST_KEY), slot, 4)
	assert_true(await eventually(func() -> bool: return client.world.inventory.get_pickup_ids().size() == 1), "client sees pickup")
	var pid := client.world.inventory.get_pickup_ids()[0]
	assert_eq(client.world.inventory.get_pickup_info(pid)["count"], 4)
	var cp := client.world.players.get_local_player()
	cp.global_position = host.world.inventory.get_pickup_info(pid)["pos"] + Vector3(0.5, 0, 0)
	await eventually(func() -> bool:
		return host.world.players.get_player_by_key(CLIENT_KEY).global_position.distance_to(host.world.inventory.get_pickup_info(pid)["pos"]) < 4.0)
	var before := client.world.inventory.get_local_inventory().count_of("copper_ore")
	client.world.inventory.request_pickup(pid)
	assert_true(await eventually(func() -> bool: return client.world.inventory.get_local_inventory().count_of("copper_ore") == before + 4))
	assert_true(await eventually(func() -> bool: return client.world.inventory.get_pickup_ids().size() == 0), "despawned on client")
	assert_eq(hinv.count_of("copper_ore"), 2)


func test_gathering_and_pickups_survive_save_reload() -> void:
	var host := await start_host()
	var g := host.world.gathering
	g.auto_tick = false
	var id := _first_node(g, "fiber_plant")
	var partial := _first_node(g, "rock")
	_stand_near(host, HOST_KEY, g.get_node_position(id))
	_no_cooldown(host)
	for i in g.get_node_def(id).hits_to_break:
		g.request_hit(id, "")
		await wait_physics_frames(1)
	g.server_tick(50.0)
	var left := g.get_respawn_left(id)
	g._hits[partial] = 2
	host.world.inventory.server_spawn_pickup("stone", 5, Vector3(4, 2, 4))
	var positions: Array[Vector3] = [g.get_node_position(1), g.get_node_position(g.get_node_ids().size())]
	assert_eq(host.world.save_service.save_now(), OK)
	host.shutdown(false)
	await wait_physics_frames(5)
	var host2 := await start_host({"new": false})
	var g2 := host2.world.gathering
	assert_eq(g2.get_node_position(1), positions[0], "same layout from the seed")
	assert_eq(g2.get_node_position(g2.get_node_ids().size()), positions[1])
	assert_false(g2.is_node_alive(id), "depleted node stays depleted")
	assert_almost_eq(g2.get_respawn_left(id), left, 2.0)
	assert_eq(int(g2._hits.get(partial, 0)), 2, "hit count restored")
	assert_false(g2.get_node_visual(id).visible)
	assert_eq(host2.world.inventory.get_pickup_ids().size(), 1, "pickup restored")


func test_torque_needs_both_module_and_drill() -> void:
	var host := await start_host({}, HOST_KEY, true)
	var g := host.world.gathering
	var inv := host.world.inventory.get_local_inventory()
	inv.set_slot(0,"drive_mod",1)
	inv.set_slot(1,"mining_drill",1)
	var vein := _first_node(g,"titanium_seam")
	assert_ne(vein,0)
	assert_true(host.world.inventory.server_equip(HOST_KEY,0))
	assert_false(g.server_hit(HOST_KEY,vein,"mining_drill"))
	assert_true(g.server_hit(HOST_KEY,vein,"mining_drill"))
