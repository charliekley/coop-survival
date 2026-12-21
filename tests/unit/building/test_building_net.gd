extends NetTest
## Multiplayer building: place / reject / deconstruct / shelter / doors / save-load / late join.

const CLIENT_KEY: String = "local:client"
const STAND_X: float = -6.0


func _stock(host: Session, key: String = CLIENT_KEY, tool: bool = true) -> void:
	var inv := host.world.inventory
	inv.server_give(key, "scrap_metal", 20)
	inv.server_give(key, "stone", 20)
	inv.server_give(key, "plant_fiber", 5)
	if tool:
		inv.server_give(key, "build_tool", 1)


## Put the client's avatar next to grid cell (0,0) and wait until the host sees it there.
func _stand_near_origin(host: Session) -> void:
	var y := host.world.get_height(STAND_X, 0.0) + 1.0
	host.world.players.server_teleport(CLIENT_KEY, Vector3(STAND_X, y, 0.0))
	await eventually(func() -> bool:
		var p := host.world.players.get_player_by_key(CLIENT_KEY)
		return p != null and absf(p.global_position.x - STAND_X) < 1.0)
	await wait_physics_frames(3)


func _foundation_xform(host: Session) -> Transform3D:
	return host.world.building.snap_transform("foundation", Transform3D(Basis.IDENTITY, Vector3.ZERO))


## Placed pieces minus the escape pod's built-in fixtures.
func _built(s: Session) -> Dictionary:
	var out := s.world.building.get_pieces()
	for id: int in s.world.building.get_pod_fixtures().values():
		out.erase(id)
	return out


func _count(s: Session, item: String, key: String = CLIENT_KEY) -> int:
	var inv := s.world.inventory.get_player_inventory(key)
	return inv.count_of(item) if inv != null else -1


func test_client_places_foundation_and_both_see_it() -> void:
	var host := await start_host()
	var client := await join_client(host)
	_stock(host)
	await _stand_near_origin(host)
	await eventually(func() -> bool: return _count(client, "build_tool") == 1 and _count(client, "stone") == 20)
	var xf := _foundation_xform(host)
	assert_eq(client.world.building.check_place(CLIENT_KEY, "foundation", xf), "", "client preview says OK")
	client.world.building.request_place("foundation", xf)
	assert_true(await eventually(func() -> bool: return _built(host).size() == 1), "host has piece")
	assert_true(await eventually(func() -> bool: return _built(client).size() == 1), "client has piece")
	var id: int = _built(host).keys()[0]
	assert_not_null(host.world.building.get_piece_node(id))
	assert_true(await eventually(func() -> bool: return client.world.building.get_piece_node(id) != null), "client node")
	var def := Content.get_build_piece("foundation")
	assert_eq(_count(host, "stone"), 20 - int(def.cost.get("stone", 0)), "cost deducted on host")
	assert_true(await eventually(func() -> bool: return _count(client, "stone") == 20 - int(def.cost.get("stone", 0))), "client mirror")
	assert_eq(host.world.building.get_piece_owner(id), CLIENT_KEY)
	# Same slot again is refused.
	assert_eq(host.world.building.check_place(CLIENT_KEY, "foundation", xf), "Already built here")


func test_locked_piece_rejected() -> void:
	var host := await start_host()
	var client := await join_client(host)
	_stock(host)
	for item: String in Content.items:
		host.world.inventory.server_give(CLIENT_KEY, item, 5)
	await _stand_near_origin(host)
	var locked := ""
	for id: String in Content.build_pieces:
		var d := Content.get_build_piece(id)
		if d.requires_blueprint != "" and not host.world.unlocks.is_build_piece_unlocked(CLIENT_KEY, id):
			locked = id
			break
	assert_ne(locked, "", "content has a locked piece")
	assert_eq(host.world.building.check_place(CLIENT_KEY, locked, _foundation_xform(host)), "Blueprint not unlocked")
	client.world.building.request_place(locked, _foundation_xform(host))
	await wait_physics_frames(10)
	assert_eq(_built(host).size(), 0)


func test_missing_materials_or_tool_rejected() -> void:
	var host := await start_host()
	var client := await join_client(host)
	await _stand_near_origin(host)
	var xf := _foundation_xform(host)
	host.world.inventory.server_give(CLIENT_KEY, "build_tool", 1)
	assert_eq(host.world.building.check_place(CLIENT_KEY, "foundation", xf), "Not enough materials")
	host.world.inventory.server_give(CLIENT_KEY, "scrap_metal", 20)
	host.world.inventory.server_give(CLIENT_KEY, "stone", 20)
	assert_eq(host.world.building.check_place(CLIENT_KEY, "foundation", xf), "")
	var inv := host.world.inventory.get_player_inventory(CLIENT_KEY)
	inv.remove_all({"build_tool": 1})
	assert_eq(host.world.building.check_place(CLIENT_KEY, "foundation", xf), "Requires a builder tool")
	var rejected: Array[String] = []
	client.world.building.placement_rejected.connect(func(r: String) -> void: rejected.append(r))
	client.world.building.request_place("foundation", xf)
	assert_true(await eventually(func() -> bool: return rejected.size() == 1), "client told why")
	assert_eq(_built(host).size(), 0)


func test_too_far_rejected() -> void:
	var host := await start_host()
	await join_client(host)
	_stock(host)
	await _stand_near_origin(host)
	var far := host.world.building.snap_transform("foundation", Transform3D(Basis.IDENTITY, Vector3(40, 0, 0)))
	assert_eq(host.world.building.check_place(CLIENT_KEY, "foundation", far), "Too far away")


func test_deconstruct_refunds() -> void:
	var host := await start_host()
	var client := await join_client(host)
	_stock(host)
	await _stand_near_origin(host)
	client.world.building.request_place("foundation", _foundation_xform(host))
	await eventually(func() -> bool: return _built(host).size() == 1)
	var id: int = _built(host).keys()[0]
	var spent := 20 - _count(host, "stone")
	assert_gt(spent, 0)
	client.world.building.request_deconstruct(id)
	assert_true(await eventually(func() -> bool: return _built(host).is_empty()), "removed on host")
	assert_eq(_count(host, "stone"), 20, "refunded")
	assert_true(await eventually(func() -> bool: return _built(client).is_empty()), "removed on client")
	assert_true(await eventually(func() -> bool: return client.world.building.get_piece_node(id) == null))


func test_deconstructing_a_full_crate_keeps_its_contents() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var b := host.world.building
	_stock(host)
	await _stand_near_origin(host)
	var pos := Vector3(STAND_X + 2.0, host.world.get_height(STAND_X + 2.0, 0.0), 0.0)
	var crate := b.server_place("storage_crate", Transform3D(Basis(), pos), CLIENT_KEY)
	assert_gt(crate, 0)
	await wait_physics_frames(2)
	host.world.inventory.get_inventory(InventoryService.container_inv_id(crate)).add("copper_ingot", 7)
	client.world.building.request_deconstruct(crate)
	assert_true(await eventually(func() -> bool: return not b.get_pieces().has(crate)), "crate removed")
	assert_eq(_count(host, "copper_ingot"), 7, "its contents went to the player who took it down")
	# Removed with no player (e.g. by the server): contents spill as pickups instead.
	var crate2 := b.server_place("storage_crate", Transform3D(Basis(), pos + Vector3(0, 0, 3)))
	await wait_physics_frames(2)
	host.world.inventory.get_inventory(InventoryService.container_inv_id(crate2)).add("resin", 4)
	var before := host.world.inventory.get_pickup_ids().size()
	b.server_remove(crate2)
	assert_eq(host.world.inventory.get_pickup_ids().size(), before + 1, "dropped on the ground, not destroyed")


func _build_hut(host: Session) -> Dictionary:
	var b := host.world.building
	var f := _foundation_xform(host)
	var y := f.origin.y
	var ids: Array[int] = [b.server_place("foundation", f)]
	for edge: Vector3 in [Vector3(0, y, 2), Vector3(0, y, -2), Vector3(2, y, 0), Vector3(-2, y, 0)]:
		var piece := "door_wall" if edge == Vector3(0, y, 2) else "wall"
		ids.append(b.server_place(piece, b.snap_transform(piece, Transform3D(Basis.IDENTITY, edge))))
	ids.append(b.server_place("roof", b.snap_transform("roof", Transform3D(Basis.IDENTITY, Vector3(0, y + 3.0, 0)))))
	return {"ids": ids, "y": y}


func test_hut_is_breathable_and_sheltered() -> void:
	var host := await start_host()
	var hut := _build_hut(host)
	var y: float = hut["y"]
	for id: int in hut["ids"]:
		assert_ne(id, 0, "piece placed")
	var inside := Vector3(0, y + 1.0, 0)
	var outside := Vector3(-8, y + 1.0, 8)  # away from the escape pod's air zone and the wreck's rooms
	assert_true(host.world.is_breathable(inside), "inside breathable")
	assert_true(host.world.is_sheltered(inside), "inside sheltered")
	assert_false(host.world.is_breathable(outside), "outside not breathable")
	assert_false(host.world.is_sheltered(outside), "outside not sheltered")


func test_door_toggle_replicates() -> void:
	var host := await start_host()
	var client := await join_client(host)
	await _stand_near_origin(host)
	var hut := _build_hut(host)
	var door_id: int = hut["ids"][1]
	var y: float = hut["y"]
	host.world.players.server_teleport(CLIENT_KEY, Vector3(-1.0, y + 1.0, 4.0))
	await eventually(func() -> bool: return host.world.players.get_player_by_key(CLIENT_KEY).global_position.z > 3.0)
	await eventually(func() -> bool: return client.world.building.get_piece_node(door_id) != null)
	var hd := host.world.building.get_piece_node(door_id) as DoorPiece
	var cd := client.world.building.get_piece_node(door_id) as DoorPiece
	assert_false(hd.is_open)
	client.world.building.request_toggle_door(door_id)
	assert_true(await eventually(func() -> bool: return hd.is_open and cd.is_open), "open on both")
	client.world.building.request_toggle_door(door_id)
	assert_true(await eventually(func() -> bool: return not hd.is_open and not cd.is_open), "closed on both")


func test_state_survives_save_and_late_join_sees_pieces() -> void:
	var host := await start_host()
	var hut := _build_hut(host)
	var door_id: int = hut["ids"][1]
	(host.world.building.get_piece_node(door_id) as DoorPiece).set_open(true, false)
	var count: int = (hut["ids"] as Array).size()
	assert_eq(host.world.save_service.save_now(), OK)
	host.shutdown(false)
	await wait_physics_frames(5)
	var host2 := await start_host({"new": false})
	assert_eq(_built(host2).size(), count, "pieces loaded")
	assert_eq(_built(host2).get(door_id), "door_wall", "entity ids preserved")
	assert_eq(host2.world.building.get_pod_fixtures().size(), host2.world.building.config.pod_fixtures.size(),
		"pod fixtures loaded once, not fitted again")
	var door := host2.world.building.get_piece_node(door_id) as DoorPiece
	assert_not_null(door)
	assert_true(door.is_open, "door state restored")
	# Late joiner sees everything including the open door.
	var late := await join_client(host2, "local:late")
	assert_true(await eventually(func() -> bool: return _built(late).size() == count), "late joiner pieces")
	assert_true(await eventually(func() -> bool:
		var d := late.world.building.get_piece_node(door_id) as DoorPiece
		return d != null and d.is_open), "late joiner door state")
	assert_true(late.world.is_breathable(Vector3(0, hut["y"] + 1.0, 0)), "late joiner registry drives air")


func test_placement_mode_ghost_lifecycle() -> void:
	var host := await start_host({}, "local:host", true)
	var b := host.world.building
	assert_false(b.is_placing())
	b.begin_placement("foundation")
	assert_true(b.is_placing())
	assert_eq(b.get_placing_piece(), "foundation")
	await wait_physics_frames(5)
	var placer := b._placer
	assert_eq(placer._guide.get_parent(), placer._ghost)
	placer._set_material(placer._mat_ok)
	assert_same(placer._guide.mesh, placer._guide_ok)
	assert_eq(placer._guide.mesh.get_surface_count(), 1)
	placer._set_material(placer._mat_bad)
	assert_same(placer._guide.mesh, placer._guide_bad)
	assert_null(placer._guide.material_override)
	b.begin_placement("door_wall")
	assert_eq(b.get_placing_piece(), "door_wall", "switching piece replaces the placer")
	await wait_physics_frames(5)
	b.cancel_placement()
	assert_false(b.is_placing())
	await wait_physics_frames(2)


func test_protected_pod_and_recorders() -> void:
	var host := await start_host({}, "local:host", true)
	var w := host.world
	var pod := w.environment.get_pod_transform()
	var t := Transform3D(Basis.IDENTITY, pod * Vector3(0, 0, 2.5))
	assert_eq(w.building._protected_space("foundation", t), "Keep the pod hatch clear")
	for pos: Vector3 in w.story.pickup_positions.values():
		t.origin = pos
		assert_ne(w.building._protected_space("wall", t), "")
	t.origin = w.unlocks.scannable_instances["crash_fabricator_0"].pos
	assert_ne(w.building._protected_space("foundation", t), "")
	t.origin.y += 10.0
	assert_eq(w.building._protected_space("foundation", t), "")


func test_undo_only_refunds_last_paid_piece_once() -> void:
	var host := await start_host()
	var client := await join_client(host)
	_stock(host)
	await _stand_near_origin(host)
	client.world.building.request_place("foundation", _foundation_xform(host))
	assert_true(await eventually(func() -> bool: return _built(host).size() == 1))
	host.world.building.request_undo()
	assert_eq(_built(host).size(), 1)
	client.world.building.request_undo()
	client.world.building.request_undo()
	assert_true(await eventually(func() -> bool: return _built(host).is_empty()))
	await wait_physics_frames(5)
	assert_eq(_count(host, "stone"), 20)
	assert_eq(_count(host, "scrap_metal"), 20)
	assert_false(host.world.building._undo.has(CLIENT_KEY))


func test_undo_expires_in_simulation_time() -> void:
	var host := await start_host()
	var client := await join_client(host)
	_stock(host)
	await _stand_near_origin(host)
	client.world.building.request_place("foundation", _foundation_xform(host))
	assert_true(await eventually(func() -> bool: return _built(host).size() == 1))
	host.world.building._physics_process(13.0)
	client.world.building.request_undo()
	assert_true(await eventually(func() -> bool: return not host.world.building._undo.has(CLIENT_KEY)))
	assert_eq(_built(host).size(), 1)


func test_supports_fit_low_corners_without_changing_shell() -> void:
	var tile := StructurePiece.new()
	add_child(tile)
	var deck: Mesh = tile.get_node("Hull").mesh
	tile.fit_supports(func(_x: float, _z: float) -> float: return -0.15)
	assert_false(tile.has_node("Feet"))
	tile.fit_supports(func(x: float, _z: float) -> float: return -3.0 if x > 0 else -0.15)
	var feet: Mesh = tile.get_node("Feet").mesh
	assert_eq(feet.get_surface_count(), 1)
	assert_gt(feet.get_aabb().position.x, 0.0)
	assert_lt(feet.get_aabb().position.y, -3.0)
	assert_same(deck, tile.get_node("Hull").mesh)
	tile.free()


func test_solo_host_can_undo() -> void:
	var host := await start_host({}, "local:host", true)
	_stock(host, "local:host")
	var y := host.world.get_height(STAND_X, 0.0) + 1.0
	host.world.players.server_teleport("local:host", Vector3(STAND_X, y, 0.0))
	await wait_physics_frames(3)
	host.world.building.request_place("foundation", _foundation_xform(host))
	assert_eq(_built(host).size(), 1)
	host.world.building.request_undo()
	assert_eq(_built(host).size(), 0)
	assert_eq(_count(host, "stone", "local:host"), 20)


func test_move_crate_keeps_identity_cargo_and_late_join_position() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var b := host.world.building
	_stock(host)
	await _stand_near_origin(host)
	var pos := Vector3(-4, host.world.get_height(-4, 0), 0)
	var target := Transform3D(Basis(Vector3.UP, PI / 2), Vector3(-4, host.world.get_height(-4, 3), 3))
	var id := b.server_place("storage_crate", Transform3D(Basis.IDENTITY, pos), CLIENT_KEY)
	var original := b.get_piece_node(id)
	var inv_id := InventoryService.container_inv_id(id)
	host.world.inventory.get_inventory(inv_id).add("copper_ingot", 7)
	await wait_physics_frames(4)
	assert_eq(b.check_place(CLIENT_KEY, "storage_crate", target, id), "")
	assert_ne(b.check_place(CLIENT_KEY, "storage_crate", Transform3D(Basis.IDENTITY, pos * 12), id), "")
	client.world.building.request_move(id, target)
	assert_true(await eventually(func() -> bool: return client.world.building.get_piece_transform(id).is_equal_approx(target)))
	assert_same(original, b.get_piece_node(id))
	assert_eq(host.world.inventory.get_inventory(inv_id).count_of("copper_ingot"), 7)
	assert_eq(_count(host, "stone"), 20)
	var late := await join_client(host, "local:late")
	assert_true(await eventually(func() -> bool: return late.world.building.get_piece_node(id) != null and late.world.building.get_piece_node(id).global_transform.is_equal_approx(target)))
	_stock(host, "local:late")
	late.world.building.request_move(id, Transform3D(Basis.IDENTITY, pos))
	await wait_physics_frames(6)
	assert_true(original.global_transform.is_equal_approx(target))


func test_solo_move_survives_reload_and_cannot_move_pod() -> void:
	var key := "local:host"
	var host := await start_host({}, key, true)
	var b := host.world.building
	_stock(host, key)
	host.world.players.server_teleport(key, Vector3(-6, host.world.get_height(-6, 0) + 1, 0))
	await wait_physics_frames(4)
	var start := Transform3D(Basis.IDENTITY, Vector3(-4, host.world.get_height(-4, 0), 0))
	var target := Transform3D(Basis.IDENTITY, Vector3(-4, host.world.get_height(-4, 3), 3))
	var id := b.server_place("storage_crate", start, key)
	var inv_id := InventoryService.container_inv_id(id)
	host.world.inventory.get_inventory(inv_id).add("copper_ingot", 7)
	var pod: int = b.get_pod_fixtures().values()[0]
	var before := b.get_piece_transform(pod)
	b.request_move(pod, target)
	assert_eq(before, b.get_piece_transform(pod))
	b.begin_placement("storage_crate", id)
	b.cancel_placement()
	assert_eq(start, b.get_piece_transform(id))
	b.request_move(id, target)
	assert_true(b.get_piece_transform(id).is_equal_approx(target))
	assert_eq(host.world.save_service.save_now(), OK)
	host.shutdown(false)
	await wait_physics_frames(5)
	var restored := await start_host({"new": false}, key, true)
	assert_true(restored.world.building.get_piece_transform(id).is_equal_approx(target))
	assert_eq(restored.world.inventory.get_inventory(inv_id).count_of("copper_ingot"), 7)


func test_move_processor_retains_recipe_progress_and_power_links() -> void:
	var key := "local:host"
	var host := await start_host({}, key, true)
	var w := host.world
	w.power.auto_tick = false
	_stock(host, key)
	w.players.server_teleport(key, Vector3(-6, w.get_height(-6, 0) + 1, 0))
	await wait_physics_frames(4)
	var start := Transform3D(Basis.IDENTITY, Vector3(-4, w.get_height(-4, 0), 0))
	var target := Transform3D(Basis.IDENTITY, Vector3(-4, w.get_height(-4, 3), 3))
	var id := w.building.server_place("smelter", start, key)
	var smelter := w.building.get_piece_node(id) as ProcessorMachine
	smelter.recipe_id = "smelt_iron"
	smelter.progress = 0.37
	assert_true(w.building.can_select_machine(id, key))
	var output := w.inventory.get_inventory(smelter.get_output_inventory_id())
	output.add("iron_ingot", 3)
	var network_events := [0]
	w.power.networks_changed.connect(func() -> void: network_events[0] += 1)
	w.building.request_move(id, target)
	assert_true(smelter.global_transform.is_equal_approx(target))
	assert_eq(network_events[0], 1)
	assert_eq(smelter.recipe_id, "smelt_iron")
	assert_almost_eq(smelter.progress, 0.37, 0.001)
	assert_eq(output.count_of("iron_ingot"), 3)
	w.building.request_move(id, Transform3D(Basis.IDENTITY, target.origin * 100))
	assert_true(smelter.global_transform.is_equal_approx(target))


func test_sensor_door_auto_open_hold_and_close() -> void:
	var host := await start_host({}, "local:host", true)
	var w := host.world
	var b := w.building
	var at := Vector3(-4, w.get_height(-4, 0), 0)
	var id := b.server_place("sensor_door", Transform3D(Basis.IDENTITY, at), "local:host")
	var door := b.get_piece_node(id) as DoorPiece
	w.players.server_teleport("local:host", at + Vector3(0, 0.5, 1.3))
	await wait_physics_frames(3)
	b._update_doors(0.2)
	assert_true(door.is_open)
	assert_true(door._door_shape.disabled)
	b.request_toggle_door(id)
	assert_false(door.is_open)
	b._update_doors(0.3)
	assert_false(door.is_open, "manual closure stays shut until the player leaves")
	w.players.server_teleport("local:host", at + Vector3(0, 0.5, 3.0))
	b._update_doors(0.2)
	w.players.server_teleport("local:host", at + Vector3(0, 0.5, 1.3))
	b._update_doors(0.2)
	assert_true(door.is_open)
	w.players.server_teleport("local:host", at + Vector3(0, 0.5, 3.0))
	b._update_doors(0.45)
	assert_true(door.is_open)
	b._update_doors(1.15)
	assert_false(door.is_open)
	assert_eq(b.objective_count("door_wall"), 1)


func test_airlock_interlocks_and_protects_occupied_threshold() -> void:
	var host := await start_host({}, "local:host", true)
	var w := host.world
	var b := w.building
	var at := Vector3(-4, w.get_height(-4, 0), -2)
	var first := b.server_place("airlock", Transform3D(Basis.IDENTITY, at), "local:host")
	var last := b.server_place("airlock", Transform3D(Basis.IDENTITY, at + Vector3.BACK * 4), "local:host")
	var a := b.get_piece_node(first) as DoorPiece
	var z := b.get_piece_node(last) as DoorPiece
	w.players.server_teleport("local:host", at + Vector3(0, 0.5, 2))
	await wait_physics_frames(2)
	b.request_toggle_door(first)
	assert_true(a.is_open)
	w.players.server_teleport("local:host", at + Vector3.UP * 0.4)
	b.request_toggle_door(last)
	assert_true(a.is_open)
	assert_false(z.is_open)
	w.players.server_teleport("local:host", at + Vector3(0, 0.5, 2))
	b.request_toggle_door(last)
	assert_false(a.is_open)
	assert_false(z.is_open)
	b._update_doors(0.7)
	assert_true(z.is_open)
	assert_false(a.is_open)
	b.request_toggle_door(first)
	b.request_toggle_door(last)
	b._update_doors(1.0)
	assert_true(z.is_open)
	assert_false(a.is_open)


func test_sensor_state_replicates_to_client() -> void:
	var host := await start_host()
	var client := await join_client(host)
	await _stand_near_origin(host)
	var pos := host.world.players.get_player_by_key(CLIENT_KEY).global_position - Vector3.BACK
	var id := host.world.building.server_place("sensor_door", Transform3D(Basis.IDENTITY, pos))
	assert_true(await eventually(func() -> bool:
		var door := client.world.building.get_piece_node(id) as DoorPiece
		return door != null and door.is_open))


func test_relay_finish_scope_reset_and_save() -> void:
	var key := "local:host"
	var host := await start_host({}, key, true)
	var b := host.world.building
	var xf := _foundation_xform(host)
	var mine := b.server_place("foundation",xf,key)
	b.server_place("wall",xf.translated(Vector3.RIGHT*2),CLIENT_KEY)
	b.server_place("foundation",xf.translated(Vector3.RIGHT*25),key)
	var code := "145265ffee001"
	assert_eq(b.server_paint(key,xf.origin,"ffffff0000003"),0)
	assert_eq(b.server_paint(key,xf.origin,"12345zff55000"),0)
	assert_eq(b.server_paint(key,xf.origin,code),1)
	assert_eq(b._finishes,{mine:code})
	assert_eq(host.world.save_service.save_now(),OK)
	host.shutdown(false)
	await wait_physics_frames(5)
	var restored := await start_host({"new":false},key,true)
	b = restored.world.building
	assert_eq(b._finishes,{mine:code})
	assert_eq(b.server_paint(key,xf.origin,""),1)
	assert_true(b._finishes.is_empty())


func test_relay_reports_without_power_and_excludes_distant_storage() -> void:
	var key := "local:host"
	var host := await start_host({}, key, true)
	var w := host.world
	w.power.auto_tick = false
	var point := Vector3(-6,w.get_height(-6,0),0)
	var xf := Transform3D(Basis.IDENTITY,point)
	var id := w.building.server_place("base_console",xf,key)
	for x in [3,6,26]:
		var crate := w.building.server_place("storage_crate",xf.translated(Vector3.LEFT*x),key)
		w.inventory.get_inventory(InventoryService.container_inv_id(crate)).add("iron_ore",5)
	w.power.tick(.25)
	var console := w.power.get_machine(id) as BaseConsole
	var report := console.survey(key)
	assert_eq(report.crates,2)
	assert_eq(report.occupied,2)
	assert_eq(report.stock,{"iron_ore":10})
	assert_eq(report.produced,0.0)
	assert_ne(console.server_configure(key,{"action":"paint","code":5}),"")


func test_relay_late_join_remote_survey_and_repaint() -> void:
	var host := await start_host()
	var b := host.world.building
	var xf := Transform3D(Basis.IDENTITY,Vector3(-4,host.world.get_height(-4,0),0))
	var id := b.server_place("base_console",xf,CLIENT_KEY)
	var wall := b.server_place("wall",xf.translated(Vector3.RIGHT*2),CLIENT_KEY)
	b.server_paint(CLIENT_KEY,xf.origin,"2222223333331")
	var client := await join_client(host)
	await _stand_near_origin(host)
	await eventually(func() -> bool: return client.world.power.get_machine(id) != null)
	assert_eq(client.world.building._finishes.get(wall,""),"2222223333331")
	var console := client.world.power.get_machine(id) as BaseConsole
	var reports := []
	console.received.connect(func(info: Dictionary) -> void: reports.append(info))
	client.world.power.request_configure(id,{"action":"paint","code":"00ff000000001"})
	await eventually(func() -> bool: return not reports.is_empty())
	assert_eq(b._finishes.get(wall,""),"00ff000000001")
	assert_eq(client.world.building._finishes.get(wall,""),"00ff000000001")
	if not reports.is_empty():
		assert_eq(reports[0].painted,1)


func test_weather_forecast_grid_and_blackout() -> void:
	var key := "local:host"
	var host := await start_host({},key,true)
	var w := host.world
	w.power.auto_tick = false
	w.time_service.paused = true
	var xf := Transform3D(Basis.IDENTITY,Vector3(-24,w.get_height(-24,0),0))
	var id := w.building.server_place("base_console",xf,key)
	var console := w.power.get_machine(id) as BaseConsole
	w.building.server_place("weather_station",xf.translated(Vector3.LEFT*3),key)
	w.power.tick(.6)
	assert_eq(console.survey(key).weather,"")
	w.time_service.set_time(w.power.config.solar_peak_time)
	w.building.server_place("solar_panel",xf.translated(Vector3.RIGHT*3),key)
	w.time_service.server_set_storm(StormCycle.Phase.CLEAR,60)
	w.power.tick(.6)
	assert_true(str(console.survey(key).weather).begins_with("Dust storm in 1:30"))
	w.time_service.server_set_storm(StormCycle.Phase.WARNING,11)
	w.power.tick(.6)
	assert_true(str(console.survey(key).weather).begins_with("Dust storm in 0:11"))
	w.time_service.server_set_storm(StormCycle.Phase.STORM,76)
	w.power.tick(.6)
	assert_true(str(console.survey(key).weather).begins_with("Clearing in 1:16"))
	w.time_service.set_time(fposmod(w.power.config.solar_peak_time+.5,1))
	w.power.tick(.6)
	assert_eq(console.survey(key).weather,"")


func test_triangular_room_holds_air_for_both_and_survives_reload() -> void:
	var host := await start_host()
	var b := host.world.building
	var ground := b.snap_transform("foundation", Transform3D(Basis.IDENTITY, Vector3(80, 0, 80)))
	var y := ground.origin.y
	var kit: Array = [
		["tri_foundation", ground],
		["tri_roof", ground.translated(Vector3.UP * 3.0)],
		["angled_door_wall", b.snap_transform("angled_door_wall", ground)],
		["wall", Transform3D(Basis.IDENTITY, ground.origin + Vector3(0, 0, -2))],
		["wall", Transform3D(Basis(Vector3.UP, PI / 2.0), ground.origin + Vector3(-2, 0, 0))],
	]
	for e: Array in kit:
		assert_gt(b.server_place(e[0], b.snap_transform(e[0], e[1]), "local:host"), 0, e[0])
	var inside := Vector3(79.2, y + 1.0, 79.2)
	var outside := Vector3(80.8, y + 1.0, 80.8)
	assert_true(b.is_enclosed(inside))
	assert_false(b.is_enclosed(outside), "the open half of the cell is outdoors")
	var client := await join_client(host)
	assert_true(await eventually(func() -> bool: return _built(client).size() == kit.size()))
	assert_true(client.world.building.is_enclosed(inside), "the client agrees")
	assert_false(client.world.building.is_enclosed(outside))
	var data: Dictionary = JSON.parse_string(JSON.stringify(b.serialize()))
	for id: int in b.get_pieces():
		b.server_remove(id)
	assert_false(b.is_enclosed(inside))
	await wait_physics_frames(3)
	b.deserialize(data)
	assert_true(b.is_enclosed(inside), "restored from the save")
	assert_false(b.is_enclosed(outside))


func test_client_builds_two_halves_and_undoes_one() -> void:
	var host := await start_host()
	var client := await join_client(host)
	_stock(host)
	await _stand_near_origin(host)
	await eventually(func() -> bool: return _count(client, "build_tool") == 1 and _count(client, "stone") == 20)
	var b := host.world.building
	var first := b.snap_transform("tri_foundation", Transform3D(Basis.IDENTITY, Vector3.ZERO))
	client.world.building.request_place("tri_foundation", first)
	assert_true(await eventually(func() -> bool: return _built(client).size() == 1))
	assert_eq(b.check_place(CLIENT_KEY, "foundation", first), "Already built here", "a whole tile no longer fits")
	# The same request again fills the other half instead of failing.
	client.world.building.request_place("tri_foundation", first)
	assert_true(await eventually(func() -> bool: return _built(client).size() == 2))
	assert_eq(b.check_place(CLIENT_KEY, "tri_foundation", first), "Already built here")
	client.world.building.request_undo()
	assert_true(await eventually(func() -> bool: return _built(client).size() == 1), "undo takes back one half")
	assert_eq(_count(host, "stone"), 18)
	# A railing needs a tile; a crafted request for thin air is refused by the host.
	assert_eq(b.check_place(CLIENT_KEY, "angled_railing", first), "")
	assert_eq(b.check_place(CLIENT_KEY, "railing", Transform3D(Basis.IDENTITY, Vector3(-8, first.origin.y, 2))), "Needs a floor under it")
