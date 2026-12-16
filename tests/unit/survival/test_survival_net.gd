extends NetTest
## Survival over host + client: oxygen, consumables, death/backpack/respawn, persistence.

const CKEY := "local:client"


func _far_pos(s: Session) -> Vector3:
	var x := 300.0
	return Vector3(x, s.world.get_height(x, x) + 2.0, x)


## Teleport the client's player and wait for the server to see it there.
func _move_client(host: Session, client: Session, pos: Vector3) -> void:
	client.world.players.get_local_player().teleport(pos)
	await eventually(func() -> bool:
		var p := host.world.players.get_player_by_key(CKEY)
		return p != null and p.global_position.distance_to(pos) < 3.0)


func _setup() -> Array:
	var host := await start_host()
	var client := await join_client(host, CKEY)
	await wait_physics_frames(5)
	host.world.survival.time_scale = 0.0   # we step time by hand
	return [host, client]


func test_oxygen_drains_in_cave_and_refills_in_pod() -> void:
	var pair := await _setup()
	var host: Session = pair[0]
	var client: Session = pair[1]
	var sv := host.world.survival
	await _move_client(host, client, host.world.environment.get_poi("cave") + Vector3.UP)
	var before := float(sv.get_stats(CKEY)["oxygen"])
	sv.server_tick(10.0)
	sv.server_flush()
	var after := float(sv.get_stats(CKEY)["oxygen"])
	assert_almost_eq(before - after, 10.0 * sv.config.oxygen_drain_per_s, 0.01)
	assert_true(await eventually(func() -> bool:
		return absf(float(client.world.survival.get_local_stats().get("oxygen", -1.0)) - after) < 0.01), "client mirror updated")
	await _move_client(host, client, host.world.environment.get_spawn_point())
	sv.server_tick(5.0)
	assert_gt(float(sv.get_stats(CKEY)["oxygen"]), after + 5.0, "refills fast in pod air")


func test_tank_raises_max_oxygen_and_consumable_restores_hunger() -> void:
	var pair := await _setup()
	var host: Session = pair[0]
	var client: Session = pair[1]
	var sv := host.world.survival
	var equip := host.world.inventory.get_inventory(InventoryService.equip_inv_id(CKEY))
	equip.set_slot(0, "o2_tank", 1)
	host.world.inventory.server_changed(equip.inventory_id)
	assert_eq(float(sv.get_stats(CKEY)["max_oxygen"]), sv.config.base_oxygen + 60.0, "tank adds capacity")
	sv.server_apply_effects(CKEY, {"hunger": -80.0})
	var hunger := float(sv.get_stats(CKEY)["hunger"])
	assert_almost_eq(hunger, sv.config.max_hunger - 80.0, 0.5)
	var inv := host.world.inventory.get_player_inventory(CKEY)
	var slot := -1
	for i in inv.size():
		if inv.get_slot(i).get("id", "") == "ration_bar":
			slot = i
	assert_gt(slot, -1, "starts with rations")
	var count := inv.count_of("ration_bar")
	client.world.inventory.request_consume(slot)
	assert_true(await eventually(func() -> bool: return inv.count_of("ration_bar") == count - 1), "consumed")
	assert_gt(float(sv.get_stats(CKEY)["hunger"]), hunger + 30.0)
	assert_true(await eventually(func() -> bool:
		return float(client.world.survival.get_local_stats().get("hunger", 0.0)) > hunger + 30.0), "client sees hunger")


func test_death_backpack_recover_and_respawn() -> void:
	var pair := await _setup()
	var host: Session = pair[0]
	var client: Session = pair[1]
	var sv := host.world.survival
	var inv := host.world.inventory.get_player_inventory(CKEY)
	host.world.inventory.server_give(CKEY, "copper_ore", 7)
	var died: Array[String] = []
	client.world.survival.player_died.connect(func(_k: String, cause: String) -> void: died.append(cause))
	var host_heard: Array[String] = []
	host.world.survival.anyone_died.connect(func(k: String, _c: String) -> void: host_heard.append(k))
	var client_heard: Array[String] = []
	client.world.survival.anyone_died.connect(func(k: String, _c: String) -> void: client_heard.append(k))
	sv.server_damage(CKEY, 1000.0, "test")
	assert_true(sv.is_dead(CKEY))
	assert_true(inv.is_empty(), "inventory moved out")
	assert_eq(sv.get_backpack_ids().size(), 1)
	var id := sv.get_backpack_ids()[0]
	var bp_inv := host.world.inventory.get_inventory(InventoryService.container_inv_id(id))
	assert_eq(bp_inv.count_of("copper_ore"), 7)
	assert_true(await eventually(func() -> bool: return client.world.survival.is_dead(CKEY)), "client sees death")
	assert_eq(died, ["test"])
	assert_eq(host_heard, [CKEY], "teammates hear about it")
	assert_true(await eventually(func() -> bool: return client_heard == [CKEY]), "every peer hears it once")
	assert_true(client.world.players.get_local_player().input_locked, "input locked")
	assert_true(await eventually(func() -> bool:
		return client.world.get_node_or_null("Entities/Backpacks/Backpack_%d" % id) != null), "client sees backpack")
	# Host recovers it.
	host.world.survival.request_recover(id)
	assert_true(await eventually(func() -> bool:
		return host.world.inventory.get_local_inventory().count_of("copper_ore") == 7), "items recovered")
	assert_true(await eventually(func() -> bool:
		return client.world.get_node_or_null("Entities/Backpacks/Backpack_%d" % id) == null), "backpack despawned")
	assert_eq(sv.get_backpack_ids().size(), 0)
	# Respawn.
	client.world.survival.request_respawn()
	assert_true(await eventually(func() -> bool: return not sv.is_dead(CKEY)), "respawned")
	assert_almost_eq(float(sv.get_stats(CKEY)["health"]), sv.config.respawn_health, 0.01)
	assert_true(await eventually(func() -> bool:
		return not client.world.players.get_local_player().input_locked), "input unlocked")


func test_recover_requires_distance() -> void:
	var pair := await _setup()
	var host: Session = pair[0]
	var client: Session = pair[1]
	var sv := host.world.survival
	await _move_client(host, client, _far_pos(host))
	await wait_physics_frames(3)
	sv.server_damage(CKEY, 1000.0, "test")
	var id := sv.get_backpack_ids()[0]
	host.world.survival.request_recover(id)   # host stands at the pod, far away
	await wait_physics_frames(5)
	assert_eq(sv.get_backpack_ids().size(), 1, "too far to recover")


func test_stats_and_backpack_persist() -> void:
	var pair := await _setup()
	var host: Session = pair[0]
	var client: Session = pair[1]
	var sv := host.world.survival
	sv.server_damage(CKEY, 30.0, "test")
	host.world.inventory.server_give("local:host", "scanner", 1)
	sv.server_apply_effects("local:host", {"hunger": -50.0})
	sv.server_damage("local:host", 1000.0, "test")
	assert_eq(sv.get_backpack_ids().size(), 1)
	assert_eq(host.world.save_service.save_now(), OK)
	host.shutdown(false)
	client.shutdown(false)
	await wait_physics_frames(5)
	var host2 := await start_host({"new": false})
	var client2 := await join_client(host2, CKEY)
	var sv2 := host2.world.survival
	assert_true(await eventually(func() -> bool:
		return not client2.world.survival.get_local_stats().is_empty()), "stats received")
	assert_almost_eq(float(client2.world.survival.get_local_stats()["health"]), 70.0, 5.0)
	assert_true(sv2.is_dead("local:host"), "dead state persisted")
	assert_eq(sv2.get_backpack_ids().size(), 1, "backpack persisted")
	var id := sv2.get_backpack_ids()[0]
	assert_true(await eventually(func() -> bool:
		return client2.world.get_node_or_null("Entities/Backpacks/Backpack_%d" % id) != null), "backpack respawned for clients")
	assert_eq(host2.world.inventory.get_inventory(InventoryService.container_inv_id(id)).count_of("scanner"), 1)


func test_respawn_at_your_cot_until_it_is_removed() -> void:
	var pair := await _setup()
	var host: Session = pair[0]
	var client: Session = pair[1]
	var sv := host.world.survival
	var spawn := host.world.environment.get_spawn_point()
	var base := spawn + Vector3(20, 0, 0)
	base.y = host.world.get_height(base.x, base.z) + 1.0
	await _move_client(host, client, base)
	var cot_pos := Vector3(base.x + 1.5, host.world.get_height(base.x + 1.5, base.z), base.z)
	var cot := host.world.building.server_place("sleeping_cot", Transform3D(Basis.IDENTITY, cot_pos), CKEY)
	assert_gt(cot, 0)
	var far := host.world.building.server_place("sleeping_cot", Transform3D(Basis.IDENTITY, cot_pos + Vector3(40, 0, 0)), CKEY)
	var heard: Array[int] = []
	client.world.survival.respawn_point_set.connect(func(_k: String, id: int) -> void: heard.append(id))
	client.world.survival.request_set_respawn(far)
	await wait_physics_frames(10)
	assert_eq(sv.get_respawn_cot(CKEY), 0, "must stand next to the cot")
	client.world.survival.request_set_respawn(cot)
	assert_true(await eventually(func() -> bool: return sv.get_respawn_cot(CKEY) == cot), "respawn point set")
	assert_true(await eventually(func() -> bool: return heard == [cot]), "client told (toast)")
	assert_lt(client.world.survival.get_local_respawn_cot_pos().distance_to(cot_pos), 0.5, "client knows where its cot is (compass)")
	# Die far away; respawn beside the cot.
	await _move_client(host, client, _far_pos(host))
	sv.server_damage(CKEY, 1000.0, "test")
	sv.server_respawn(CKEY)
	var p := host.world.players.get_player_by_key(CKEY)
	assert_true(await eventually(func() -> bool: return p.global_position.distance_to(cot_pos) < 3.0), "woke up at the cot")
	# Saved with the world.
	var data := sv.serialize()
	sv.deserialize(JSON.parse_string(JSON.stringify(data)))
	assert_eq(sv.get_respawn_cot(CKEY), cot, "respawn point survives a save")
	client.world.survival.local_respawn_cot = 0
	sv.on_peer_ready(host.get_player_by_key(CKEY))
	assert_true(await eventually(func() -> bool: return client.world.survival.local_respawn_cot == cot), "rejoiners learn their cot")
	assert_eq(heard.size(), 1, "quietly (no second toast)")
	# Cot gone: back to the pod.
	host.world.building.server_remove(cot)
	await wait_physics_frames(2)
	assert_eq(sv.get_respawn_cot(CKEY), 0)
	assert_eq(sv.get_respawn_position(CKEY), spawn, "falls back to the pod")


func test_relaxed_world_is_gentler() -> void:
	var host := await start_host({"difficulty": "relaxed"}, "local:host", true)
	var sv := host.world.survival
	assert_true(sv.is_relaxed(), "difficulty comes from the new-world options")
	assert_eq(str(host.world.info["difficulty"]), "relaxed", "and is stored in the world info (saved)")
	assert_almost_eq(sv.creature_damage(10.0), 10.0 * sv.config.relaxed_creature_damage_mult, 0.001)
	assert_almost_eq(sv.oxygen_seconds(30.0), 30.0 / (sv.config.oxygen_drain_per_s * sv.config.relaxed_o2_drain_mult), 0.01)
	var normal := SurvivalModel.new_stats(sv.config, 60.0)
	var relaxed := SurvivalModel.new_stats(sv.config, 60.0)
	SurvivalModel.step(normal, 10.0, false, 60.0, sv.config)
	SurvivalModel.step(relaxed, 10.0, false, 60.0, sv.config, sv.config.relaxed_o2_drain_mult, sv.config.relaxed_needs_drain_mult)
	assert_gt(float(relaxed["oxygen"]), float(normal["oxygen"]), "oxygen lasts longer")
	assert_gt(float(relaxed["hunger"]), float(normal["hunger"]), "hunger drains slower")
	var plain := await start_host({}, "local:other", true)
	assert_false(plain.world.survival.is_relaxed(), "normal by default")


func test_backpack_overflow_stays_in_pack() -> void:
	var host := await start_host({}, "local:host", true)
	var key := host.local_player_key()
	var w := host.world
	var inv := w.inventory.get_player_inventory(key)
	inv.clear()
	inv.add("plant_fiber", 6)
	w.survival._drop_backpack(key, w.get_local_player().global_position)
	var id := w.survival.get_backpack_ids()[0]
	inv.add("stone", 100000)
	w.survival.request_recover(id)
	assert_true(w.survival.get_backpack_ids().has(id))
	assert_eq(w.inventory.get_inventory(InventoryService.container_inv_id(id)).count_of("plant_fiber"), 6)
	inv.clear()
	w.survival.request_recover(id)
	assert_eq(inv.count_of("plant_fiber"), 6)
	assert_false(w.survival.get_backpack_ids().has(id))
