extends NetTest
## Multiplayer: a client configures an assembler, a transfer link and a sorter; the host validates and
## runs them; the client (and a late joiner) see the settings; settings and links survive save/load.


func _place(host: Session, piece: String, pos: Vector3) -> Machine:
	var id := host.world.building.server_place(piece, Transform3D(Basis(), pos))
	return host.world.power.get_machine(id)


## Walks the client's player away from the pod (its locker would collect assembler output) and
## returns a spot next to them, as the host sees it.
func _client_base(host: Session, client: Session) -> Vector3:
	var far := host.world.environment.get_poi("crash_site") + Vector3(-30, 0, 30)
	far.y = host.world.get_height(far.x, far.z) + 1.0
	var lp := client.world.get_local_player()
	var p := host.world.players.get_player_by_key(client_key(client))
	await eventually(func() -> bool:
		lp.global_position = far
		lp.velocity = Vector3.ZERO
		return p.global_position.distance_to(far) < 1.5, 5.0)
	return p.global_position + Vector3(0, 0, 2)


func test_client_configures_host_runs_client_sees() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var w := host.world
	w.power.auto_tick = false
	w.power.vent_provider = func(_p: Vector3, _r: float) -> bool: return true
	var base: Vector3 = await _client_base(host, client)
	var geo := _place(host, "geothermal_tap", base + Vector3(0, 0, 6))
	var asm := _place(host, "assembler", base + Vector3(2, 0, 0)) as AssemblerMachine
	var crate := _place(host, "storage_crate", base + Vector3(4, 0, 0))
	var sorter := _place(host, "auto_sorter", base + Vector3(-2, 0, 0)) as SorterMachine
	assert_not_null(geo)
	w.inventory.get_inventory(crate.get_input_inventory_id()).add("scrap_metal", 4)
	assert_true(await eventually(func() -> bool:
		return client.world.power.get_machine(asm.entity_id) != null and client.world.power.get_machine(sorter.entity_id) != null, 5.0), "client has the machines")
	client.world.power.request_configure(asm.entity_id, {"recipe": "metal_plate"})
	client.world.power.request_configure(sorter.entity_id, {"rules": [{"crate": crate.entity_id, "filter": "*"}]})
	client.world.power.request_configure(asm.entity_id + 999, {"recipe": "metal_plate"})
	assert_true(await eventually(func() -> bool: return asm.get_recipe_id() == "metal_plate" and not sorter.get_rules().is_empty(), 5.0), "host applied the client's settings")
	PowerTestHelper.advance(w, 30.0)
	assert_gt(w.inventory.get_inventory(crate.get_input_inventory_id()).count_of("metal_plate"), 0, "host assembled plates")
	var mirror := client.world.power.get_machine(asm.entity_id) as AssemblerMachine
	assert_true(await eventually(func() -> bool: return mirror.get_recipe_id() == "metal_plate" and mirror.status_text != "", 5.0), "client sees the recipe and status")
	var late := await join_client(host, "local:late")
	assert_true(await eventually(func() -> bool:
		var m := late.world.power.get_machine(sorter.entity_id) as SorterMachine
		return m != null and m.get_rules().size() == 1, 5.0), "late joiner gets the sorter rules")


func test_far_client_cannot_configure() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var asm := _place(host, "assembler", (await _client_base(host, client)) + Vector3(40, 0, 0)) as AssemblerMachine
	assert_true(await eventually(func() -> bool: return client.world.power.get_machine(asm.entity_id) != null, 5.0))
	client.world.power.request_configure(asm.entity_id, {"recipe": "metal_plate"})
	await wait_physics_frames(20)
	assert_eq(asm.get_recipe_id(), "", "out of reach: refused")


func test_links_and_settings_survive_save_and_load() -> void:
	var host := await start_host({}, "local:host", true)
	var base := host.world.environment.get_spawn_point() + Vector3(0, 0, 12)
	var a := _place(host, "storage_crate", base)
	var b := _place(host, "storage_crate", base + Vector3(4, 0, 0))
	var link := _place(host, "transfer_link", base + Vector3(2, 0, 0)) as TransferLinkMachine
	var asm := _place(host, "assembler", base + Vector3(0, 0, 3)) as AssemblerMachine
	assert_eq(link.server_configure("local:host", {"from": a.entity_id, "to": b.entity_id, "item": "stone"}), "")
	assert_eq(asm.server_configure("local:host", {"recipe": "metal_plate"}), "")
	var link_id := link.entity_id
	var asm_id := asm.entity_id
	assert_eq(host.world.save_service.save_now(), OK)
	host.shutdown(false)
	await wait_physics_frames(5)
	var host2 := await start_host({"new": false}, "local:host", true)
	var link2 := host2.world.power.get_machine(link_id) as TransferLinkMachine
	assert_not_null(link2, "link restored")
	assert_eq(link2.get_from_id(), a.entity_id)
	assert_eq(link2.get_to_id(), b.entity_id)
	assert_eq(link2.get_item_filter(), "stone")
	assert_eq((host2.world.power.get_machine(asm_id) as AssemblerMachine).get_recipe_id(), "metal_plate")
