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
	var outside := Vector3(-8, y + 1.0, 0)  # away from the escape pod's air zone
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
	b.begin_placement("door_wall")
	assert_eq(b.get_placing_piece(), "door_wall", "switching piece replaces the placer")
	await wait_physics_frames(5)
	b.cancel_placement()
	assert_false(b.is_placing())
	await wait_physics_frames(2)
