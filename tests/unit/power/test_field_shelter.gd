extends NetTest
## The Expedition Kit: deployed out of the hand, a short-lived pocket of air, shelter and power, packed up
## again with everything in it. Host decides, clients and late joiners see the same thing.

const KIT := "expedition_kit"
const SPENT := "expedition_kit_spent"
const PIECE := "field_shelter"
const HOST := "local:host"


func _spot(w: World) -> Vector3:
	# Nearest level, free ground away from the pod. The check wants the player next to it.
	var player := w.players.get_player_by_key(HOST)
	var origin := w.environment.get_poi("crash_site")
	for ring in range(3, 12):
		for i in 16:
			var a := TAU * i / 16.0
			var p := origin + Vector3(cos(a), 0, sin(a)) * ring * 8.0
			p.y = w.get_height(p.x, p.z)
			if not MachinePlacement.is_level(w, p, 5.0, 1.1):
				continue
			player.global_position = p + Vector3(0, 0.3, 3.2)
			if w.building.check_place(HOST, PIECE, Transform3D(Basis(), p)) == "":
				return p
	return Vector3.INF


## A solo or hosted world with the host standing on level ground with a kit, power ticked by hand.
func _start(solo := true) -> Session:
	var host := await start_host({}, HOST, solo)
	var w := host.world
	w.power.auto_tick = false
	w.creatures.ai_enabled = false
	w.inventory.server_give(HOST, KIT, 1)
	var at := _spot(w)
	assert_ne(at, Vector3.INF, "level ground near the crash site")
	if at != Vector3.INF:
		w.players.get_player_by_key(HOST).teleport(at + Vector3(0, 0.3, 3.2))
	return host


func _deploy(host: Session, seconds := 3.0) -> FieldShelter:
	var w := host.world
	var p := w.players.get_player_by_key(HOST)
	var at := p.global_position + Vector3(0, 0, -3.2)
	at.y = w.get_height(at.x, at.z)
	w.building.request_place(PIECE, Transform3D(Basis(), at))
	var found := w.building.get_pieces_of(PIECE)
	assert_eq(found.size(), 1, "deployed")
	if found.is_empty():
		return null
	var s := w.power.get_machines().filter(func(m: Machine) -> bool: return m is FieldShelter)[0] as FieldShelter
	PowerTestHelper.advance(w, seconds, 0.1)
	return s


func _count(w: World, key: String, item: String) -> int:
	return w.inventory.get_player_inventory(key).count_of(item)


func _locker(w: World, s: FieldShelter) -> Inventory:
	return w.inventory.get_inventory(s.get_input_inventory_id())


func _pack(w: World, s: FieldShelter) -> void:
	w.power.request_configure(s.entity_id, {"action": "pack"})


func test_deploys_from_the_pack_and_gives_air_and_shelter_once_open() -> void:
	var host := await _start()
	var w := host.world
	w.inventory.get_player_inventory(HOST).remove("build_tool", 99)
	assert_false(w.unlocks.is_blueprint_unlocked(HOST, "bp_expedition"), "no blueprint needed to use one")
	var s := _deploy(host, 1.0)
	assert_eq(_count(w, HOST, KIT), 0, "the kit is the cost")
	var inside := s.global_position + Vector3(0, 0.9, 0)
	assert_false(w.is_breathable(inside), "still unfolding")
	PowerTestHelper.advance(w, 2.0, 0.1)
	assert_true(s.is_live())
	assert_true(w.is_breathable(inside), "air inside")
	assert_true(w.is_sheltered(inside), "sheltered inside")
	var outside := s.global_position + Vector3(0, 0.9, 3.2)
	assert_false(w.is_breathable(outside), "no air outside")
	assert_false(s.provides_shelter_at(outside), "no shelter outside")


func test_refused_without_a_kit_or_on_steep_ground() -> void:
	var host := await _start()
	var w := host.world
	var p := w.players.get_player_by_key(HOST)
	var at := Transform3D(Basis(), p.global_position + Vector3(0, -0.3, -3.2))
	w.power.vent_provider = Callable()
	assert_true(MachinePlacement.is_level(w, at.origin, 1.9, 1.1))
	assert_false(MachinePlacement.is_level(w, at.origin + Vector3.UP * 3.0, 1.9, 1.1), "a floor off the ground is not level")
	w.inventory.get_player_inventory(HOST).remove(KIT, 1)
	w.building.request_place(PIECE, at)
	assert_eq(w.building.get_pieces_of(PIECE).size(), 0, "no kit, no shelter")


func test_powers_a_neighbour_and_drains_faster_for_it() -> void:
	var host := await _start()
	var w := host.world
	var s := _deploy(host)
	assert_eq(s.get_power_output(), 10.0)
	var before := s.get_seconds_left()
	PowerTestHelper.advance(w, 60.0)
	var alone := before - s.get_seconds_left()
	assert_almost_eq(alone, 60.0, 3.0, "charge is time")
	var id := w.building.server_place("oxygenator", Transform3D(Basis(), s.global_position + Vector3(3.5, 0, 0)))
	var unit := w.power.get_machine(id)
	assert_not_null(unit)
	before = s.get_seconds_left()
	PowerTestHelper.advance(w, 60.0)
	assert_true(unit.powered, "runs an oxygenator")
	assert_gt(before - s.get_seconds_left(), alone + 5.0, "and pays for it")


func test_runs_out_but_keeps_the_locker() -> void:
	var host := await _start()
	var w := host.world
	var s := _deploy(host)
	_locker(w, s).add("stone", 5)
	PowerTestHelper.advance(w, 640.0)
	var inside := s.global_position + Vector3(0, 0.9, 0)
	assert_false(s.is_live())
	assert_false(w.is_breathable(inside), "air is gone")
	assert_false(s.provides_shelter_at(inside), "and the shelter")
	assert_eq(s.get_power_output(), 0.0)
	assert_eq(_locker(w, s).count_of("stone"), 5, "nothing in the locker is lost")
	_pack(w, s)
	PowerTestHelper.advance(w, 2.0, 0.1)
	await wait_physics_frames(3)
	assert_eq(_count(w, HOST, SPENT), 1)
	assert_eq(_count(w, HOST, "stone"), 5)


func test_packing_returns_everything_once() -> void:
	var host := await _start()
	var w := host.world
	var s := _deploy(host, 30.0)
	_locker(w, s).add("stone", 7)
	var id := s.entity_id
	_pack(w, s)
	_pack(w, s)
	PowerTestHelper.advance(w, 4.0, 0.1)
	await wait_physics_frames(3)
	assert_null(w.power.get_machine(id), "gone")
	assert_eq(w.building.get_pieces_of(PIECE).size(), 0)
	assert_eq(_count(w, HOST, "stone"), 7, "locker came along, once")
	assert_eq(_count(w, HOST, SPENT), 1, "the charge is used")
	assert_eq(_count(w, HOST, KIT), 0)


func test_unused_kit_comes_back_whole() -> void:
	var host := await _start()
	var w := host.world
	var s := _deploy(host, 1.0)
	_pack(w, s)
	PowerTestHelper.advance(w, 3.0, 0.1)
	await wait_physics_frames(3)
	assert_eq(_count(w, HOST, KIT), 1)
	assert_eq(_count(w, HOST, SPENT), 0)


func test_full_backpack_and_leaving_reopen_the_hood() -> void:
	var host := await _start()
	var w := host.world
	var s := _deploy(host, 10.0)
	_locker(w, s).add("stone", 3)
	var inv := w.inventory.get_player_inventory(HOST)
	var kept := inv.to_data()
	inv.clear()
	inv.add("wood" if Content.has_item("wood") else "scrap_metal", 100000)
	_pack(w, s)
	PowerTestHelper.advance(w, 3.0, 0.1)
	await wait_physics_frames(3)
	assert_true(is_instance_valid(s) and s.is_live(), "no room: it stays")
	assert_eq(_locker(w, s).count_of("stone"), 3)
	inv.load_data(kept)
	# Walks off while it folds.
	_pack(w, s)
	PowerTestHelper.advance(w, 0.5, 0.1)
	assert_lt(s.open_amount, 1.0, "folding")
	w.players.get_player_by_key(HOST).global_position += Vector3(0, 0, 40)
	PowerTestHelper.advance(w, 2.0, 0.1)
	await wait_physics_frames(2)
	PowerTestHelper.advance(w, 4.0, 0.1)
	assert_true(is_instance_valid(s) and s.is_live(), "nobody to take it: back up")
	assert_eq(_locker(w, s).count_of("stone"), 3)
	assert_eq(_count(w, HOST, SPENT), 0)


func test_bad_requests_and_the_builder_tool_do_nothing() -> void:
	var host := await _start()
	var w := host.world
	var s := _deploy(host, 10.0)
	for bad: Dictionary in [{}, {"action": 3}, {"action": ["pack"]}, {"action": "explode"}, {"action": null}]:
		w.power.request_configure(s.entity_id, bad)
	PowerTestHelper.advance(w, 3.0, 0.1)
	assert_eq(s.open_amount, 1.0)
	w.inventory.server_give(HOST, "build_tool", 1)
	w.building.request_deconstruct(s.entity_id)
	w.building.request_undo()
	await wait_physics_frames(3)
	assert_eq(w.building.get_pieces_of(PIECE).size(), 1, "only packed up by its own button")


func test_save_and_load_keep_charge_and_locker() -> void:
	var host := await _start()
	var w := host.world
	var s := _deploy(host, 200.0)
	_locker(w, s).add("stone", 4)
	var id := s.entity_id
	var left := s.get_seconds_left()
	assert_eq(w.save_service.save_now(), OK)
	host.shutdown(false)
	await wait_physics_frames(5)
	var again := await start_host({"new": false}, HOST, true)
	var s2 := again.world.power.get_machine(id) as FieldShelter
	assert_not_null(s2, "restored")
	assert_almost_eq(s2.get_seconds_left(), left, 5.0)
	assert_eq(s2.open_amount, 1.0, "still standing")
	assert_eq(_locker(again.world, s2).count_of("stone"), 4)


func test_client_deploys_shares_and_packs_and_late_joiners_see_it() -> void:
	var host := await _start(false)
	var w := host.world
	var client := await join_client(host)
	var ck := client_key(client)
	var hp := w.players.get_player_by_key(HOST)
	var at := hp.global_position + Vector3(0, 0, -3.2)
	at.y = w.get_height(at.x, at.z)
	var lp := client.world.get_local_player()
	var seen := w.players.get_player_by_key(ck)
	assert_true(await eventually(func() -> bool:
		lp.global_position = at + Vector3(1.0, 0.3, 3.0)
		lp.velocity = Vector3.ZERO
		return seen.global_position.distance_to(lp.global_position) < 0.5, 5.0))
	# Without a kit the client gets nothing.
	client.world.building.request_place(PIECE, Transform3D(Basis(), at))
	await wait_physics_frames(15)
	assert_eq(w.building.get_pieces_of(PIECE).size(), 0, "refused by the host")
	w.inventory.server_give(ck, KIT, 1)
	client.world.building.request_place(PIECE, Transform3D(Basis(), at))
	assert_true(await eventually(func() -> bool: return client.world.building.get_pieces_of(PIECE).size() == 1, 5.0), "client sees it")
	var id := (w.power.get_machines().filter(func(m: Machine) -> bool: return m is FieldShelter)[0] as Machine).entity_id
	PowerTestHelper.advance(w, 20.0, 0.1)
	var inside := at + Vector3(0, 0.9, 0)
	assert_true(await eventually(func() -> bool: return client.world.is_breathable(inside) and client.world.is_sheltered(inside), 5.0), "air on the client too")
	var late := await join_client(host, "local:late")
	assert_true(await eventually(func() -> bool:
		var m := late.world.power.get_machine(id) as FieldShelter
		return m != null and m.is_live() and late.world.is_breathable(inside), 5.0), "late joiner")
	client.world.power.request_configure(id, {"action": "pack"})
	var s := w.power.get_machine(id) as FieldShelter
	assert_true(await eventually(func() -> bool: return s.status_text == "Folding", 5.0), "host accepted")
	PowerTestHelper.advance(w, 2.0, 0.1)
	assert_true(await eventually(func() -> bool:
		return client.world.building.get_pieces_of(PIECE).is_empty() and late.world.building.get_pieces_of(PIECE).is_empty() \
			and _count(client.world, ck, SPENT) == 1, 5.0), "gone everywhere, spent kit in the client's pack")


func test_packer_disconnecting_reopens_it() -> void:
	var host := await _start()
	var w := host.world
	var s := _deploy(host, 10.0)
	s.server_configure("local:nobody", {"action": "pack"})
	assert_eq(s.status_text.begins_with("Folding"), false, "nobody there: refused")
	s._packing = "local:nobody"   # left the session between pressing the button and the last fold
	PowerTestHelper.advance(w, 2.0, 0.1)
	await wait_physics_frames(2)
	PowerTestHelper.advance(w, 4.0, 0.1)
	assert_true(is_instance_valid(s) and s.is_live())


## The doorway is open and the floor low enough to step on: walking straight in works, the back is a wall.
func test_player_can_walk_in() -> void:
	var host := await _start()
	var w := host.world
	var s := _deploy(host, 5.0)
	var p := w.players.get_player_by_key(HOST)
	var space := w.get_world_3d().direct_space_state
	var body := CapsuleShape3D.new()
	body.radius = 0.35
	body.height = 1.7
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = body
	q.exclude = [p.get_rid()]
	q.collision_mask = p.collision_mask
	await wait_physics_frames(2)
	for z: float in [2.6, 2.0, 1.2, 0.4, 0.0]:
		q.transform = Transform3D(Basis(), s.to_global(Vector3(0, 1.12, z)))
		assert_true(space.intersect_shape(q, 1).is_empty(), "free at z %.1f" % z)
	q.transform = Transform3D(Basis(), s.to_global(Vector3(0, 1.12, -2.0)))
	assert_false(space.intersect_shape(q, 1).is_empty(), "solid at the back")


func test_using_the_kit_starts_placement_and_switching_away_stops_it() -> void:
	var host := await _start()
	var w := host.world
	var p := w.get_local_player()
	var inv := w.inventory.get_player_inventory(HOST)
	for i in inv.size():
		if not inv.is_slot_empty(i) and str(inv.get_slot(i)["id"]) == KIT:
			p.select_slot(i)
	assert_true(await eventually(func() -> bool: return p.held_item_id == KIT, 3.0), "kit in hand")
	p.use_primary()
	assert_eq(w.building.get_placing_piece(), PIECE)
	p.select_slot(1 if p.selected_slot != 1 else 2)
	assert_true(await eventually(func() -> bool: return not w.building.is_placing(), 3.0), "put away: ghost gone")


func test_draws_little() -> void:
	var s := FieldShelter.new()
	s._build_visuals()
	s._pose(0.0)
	s._pose(0.5)
	s._pose(1.0)
	var draws := 0
	var tris := 0
	for c: Node in s.find_children("*", "GeometryInstance3D", true, false):
		draws += 1
		if c is MultiMeshInstance3D:
			tris += (c as MultiMeshInstance3D).multimesh.mesh.get_faces().size() / 3 * FieldShelter.HOOD_PANELS
		else:
			tris += (c as MeshInstance3D).mesh.get_faces().size() / 3
	gut.p("field shelter: %d draws, %d triangles" % [draws, tris])
	assert_lt(draws, 7)
	assert_lt(tris, 9000)
	s.free()
	FieldShelter.clear_cache()
