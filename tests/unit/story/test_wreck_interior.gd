extends NetTest
## Wreck interior: geometry fits the ground and a walking player, the sealed hatch opens by cell or drill,
## finds are handed out once, and everybody (late joiners and reloads too) sees the same state.

const SEEDS: Array[int] = [1234, 7, 99, 2024, 31337]
const WALK_LIMIT: int = 420
const NEAR: float = 0.35
## Local waypoints: up the airlock ramp, through every room, out of the far end.
const ROUTE: Array[Vector3] = [
	Vector3(7.5, 0, 5.15), Vector3(3.5, 0, 5.15), Vector3(1.95, 0, 5.15), Vector3(0.45, 0, 5.15),
	Vector3(1.95, 0, 5.15), Vector3(1.95, 0, 2.05), Vector3(0.0, 0, 2.05), Vector3(1.95, 0, 2.05),
	Vector3(1.95, 0, 8.45), Vector3(-0.6, 0, 8.6), Vector3(-1.2, 0, 9.6), Vector3(-0.6, 0, 8.6),
	Vector3(1.95, 0, 8.45), Vector3(1.95, 0, 14.0),
]


func _frame(s: Session) -> Transform3D:
	return WreckInterior.frame(s.world.environment)


func _spot(s: Session, id: String) -> Vector3:
	var stand: Dictionary = {
		"cell": Vector3(-0.2, 0.1, 9.0), "socket": Vector3(1.95, 0.1, 3.0), "hatch": Vector3(1.95, 0.1, 2.05),
		"quarters": Vector3(-0.6, 0.1, 8.6), "galley": Vector3(0.45, 0.1, 5.15), "stores": Vector3(0.0, 0.1, 2.05),
	}
	return _frame(s) * (stand[id] as Vector3)


## Puts the player of `s` next to a target and waits until the host agrees they are there.
func _stand(host: Session, s: Session, id: String) -> void:
	var at := _spot(s, id)
	s.world.get_local_player().teleport(at)
	var key := s.local_player_key()
	await eventually(func() -> bool:
		return host.get_player_by_key(key) != null \
			and host.world.players.get_player_by_key(key).global_position.distance_to(at) < 1.0, 4.0, "moved to " + id)


func _count(host: Session, key: String, item: String) -> int:
	return host.world.inventory.get_player_inventory(key).count_of(item)


func test_deck_sits_on_the_ground_for_many_seeds() -> void:
	for world_seed: int in SEEDS:
		var env := (load("res://game/environment/environment.tscn") as PackedScene).instantiate() as GameEnvironment
		add_child_autofree(env)
		env.build(world_seed)
		var frame := WreckInterior.frame(env)
		for x: float in [-2.9, 0.0, 2.8, 4.2]:
			for z: float in [1.0, 5.15, 8.0, 11.6]:
				var at := frame * Vector3(x, 0, z)
				var ground := env.get_height(at.x, at.z)
				assert_lt(ground, at.y, "seed %d: soil under the deck at %s,%s" % [world_seed, x, z])
				assert_gt(ground, at.y - 0.5, "seed %d: no gap under the deck at %s,%s" % [world_seed, x, z])
		# The ramps end below the soil, so there is never a step up onto them.
		for foot: Vector3 in [Vector3(5.7, -0.5, 5.15), Vector3(1.975, -0.5, 13.1)]:
			var at := frame * foot
			assert_gt(env.get_height(at.x, at.z), at.y, "seed %d: ramp reaches the ground" % world_seed)


func test_a_player_can_walk_through_every_room_and_out() -> void:
	var host := await start_host({}, "local:host", true)
	host.world.creatures.ai_enabled = false
	host.world.story.wreck.deserialize({"hatch_open": true})
	var frame := _frame(host)
	var p := host.world.get_local_player()
	p.set_physics_process(false)
	var start := frame * ROUTE[0]
	start.y = host.world.environment.get_height(start.x, start.z) + 0.1
	p.global_position = start
	p.velocity = Vector3.ZERO
	await wait_physics_frames(2)
	for i in range(1, ROUTE.size()):
		var goal := frame * ROUTE[i]
		var steps := 0
		while Vector2(p.global_position.x - goal.x, p.global_position.z - goal.z).length() > NEAR and steps < WALK_LIMIT:
			steps += 1
			p.rotation.y = 0.0
			var to := Vector2(goal.x - p.global_position.x, goal.z - p.global_position.z).normalized()
			p.move_with_input(to, false, false, 1.0 / 60.0)
			await get_tree().physics_frame
		assert_lt(steps, WALK_LIMIT, "walked to waypoint %d %s, stopped at %s" % [i, ROUTE[i], frame.affine_inverse() * p.global_position])
		if steps >= WALK_LIMIT:
			return


func test_client_takes_the_cell_and_opens_the_hatch_for_everyone() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var key := client_key(client)
	var theirs := client.world.story.wreck
	var ours := host.world.story.wreck
	# Out of reach: nothing happens.
	theirs.request_use("cell")
	await wait_physics_frames(15)
	assert_false(ours.cell_taken, "too far away")
	await _stand(host, client, "socket")
	theirs.request_use("socket")
	theirs.request_use("stores")
	theirs.request_use("no_such_thing")
	await wait_physics_frames(15)
	assert_false(ours.hatch_open, "no cell in hand")
	assert_true(ours.searched.is_empty(), "the stores are out of reach behind the hatch")
	await _stand(host, client, "cell")
	theirs.request_use("cell")
	assert_true(await eventually(func() -> bool: return theirs.cell_taken), "client sees the cell gone")
	assert_eq(_count(host, key, "power_cell"), 1)
	theirs.request_use("cell")
	await _stand(host, client, "socket")
	theirs.request_use("socket")
	assert_true(await eventually(func() -> bool: return theirs.hatch_open and theirs.powered), "hatch opened on the client")
	assert_eq(_count(host, key, "power_cell"), 0, "one cell given, one spent")
	await _stand(host, client, "stores")
	var before := _count(host, key, "circuit_board")
	theirs.request_use("stores")
	theirs.request_use("stores")
	assert_true(await eventually(func() -> bool: return theirs.searched.has("stores")), "searched")
	await wait_physics_frames(10)
	assert_eq(_count(host, key, "circuit_board") - before, int(WreckService.LOOT["stores"]["circuit_board"]), "handed out once")
	# A player who joins afterwards sees the opened wreck, and an open way.
	var late := await join_client(host, "local:late")
	assert_true(await eventually(func() -> bool: return late.world.story.wreck.hatch_open), "late joiner sees it open")
	assert_true(late.world.story.wreck.searched.has("stores"))
	var interior := late.world.environment.find_child(WreckInterior.NODE_NAME, true, false) as WreckInterior
	await wait_physics_frames(2)
	assert_true(((interior.bodies["hatch"] as Node).get_node("Shape") as CollisionShape3D).disabled, "no invisible door")


func test_only_a_drill_you_carry_cuts_the_hatch() -> void:
	var host := await start_host({}, "local:host", true)
	var key := host.local_player_key()
	var wreck := host.world.story.wreck
	assert_true(WreckService.can_cut("mining_drill"))
	for id: String in ["pickaxe", "survival_knife", "scanner", "", "nonsense"]:
		assert_false(WreckService.can_cut(id), id)
	await _stand(host, host, "hatch")
	wreck.request_cut("mining_drill")
	assert_eq(wreck.cut_hits, 0, "not carrying one")
	host.world.inventory.server_give(key, "mining_drill", 1)
	for i in WreckService.CUT_HITS:
		assert_false(wreck.hatch_open)
		wreck.request_cut("mining_drill")
	assert_true(wreck.hatch_open)
	assert_false(wreck.powered, "cut open, so still dark")


func test_state_survives_a_save_and_old_saves_load_sealed() -> void:
	var host := await start_host({}, "local:host", true)
	var story := host.world.story
	story.wreck.deserialize({"cell_taken": true, "hatch_open": true, "powered": true, "cut": 2, "searched": ["galley", "bogus", "galley"]})
	var saved: Dictionary = JSON.parse_string(JSON.stringify(story.serialize()))
	story.wreck.deserialize({})
	assert_false(story.wreck.hatch_open or story.wreck.cell_taken)
	story.deserialize(saved)
	assert_true(story.wreck.hatch_open and story.wreck.powered and story.wreck.cell_taken)
	assert_eq(story.wreck.searched, ["galley"] as Array[String], "unknown and repeated ids dropped")
	saved.erase(StoryService.SAVE_WRECK)
	story.deserialize(saved)
	assert_false(story.wreck.hatch_open, "a save from before the interior starts sealed")


func test_rooms_shelter_and_keep_their_ways_clear() -> void:
	var host := await start_host({}, "local:host", true)
	var frame := _frame(host)
	for id: String in ["cell", "galley", "stores"]:
		assert_true(host.world.is_sheltered(_spot(host, id)), id)
	assert_false(host.world.is_sheltered(frame * Vector3(9, 0.1, 5.15)))
	var box := AABB(-Vector3.ONE * 0.4, Vector3.ONE * 0.8)
	for local: Vector3 in [Vector3(1.95, 0.5, 9), Vector3(5, 0.5, 5.15), Vector3(1.1, 0.5, 2.05), Vector3(1.95, 0.5, 13)]:
		var at := box
		at.position += frame * local
		assert_true(WreckInterior.blocks_way(frame, at), "%s stays clear" % local)
	for local: Vector3 in [Vector3(12, 0.5, 5.15), Vector3(-8, 0.5, 5), Vector3(-3.7, 1.5, 5.4)]:
		var at := box
		at.position += frame * local
		assert_false(WreckInterior.blocks_way(frame, at), "%s is free to build" % local)


func test_scans_and_loot_are_real_content() -> void:
	for id: String in WreckInterior.SCANS:
		var def := Content.get_scannable(id)
		assert_not_null(def, id)
		if def != null:
			var log_def := Content.get_log(def.grants_log)
			assert_not_null(log_def, def.grants_log)
			assert_eq(log_def.arc, StoryService.WRECK_ARC)
	for id: String in WreckService.LOOT:
		assert_true(WreckInterior.TARGETS.has(id) and WreckInterior.DOORS.has(id), id)
		for item: String in WreckService.LOOT[id]:
			assert_not_null(Content.get_item(item), item)


func test_nothing_to_gather_grows_inside() -> void:
	for world_seed: int in [1234, 7]:
		var host := await start_host({"seed": world_seed, "world_name": "w%d" % world_seed}, "local:host", true)
		var inverse := _frame(host).affine_inverse()
		var room := AABB(Vector3(-2.9, -1, 1), Vector3(8.6, 3.4, 12))
		var found := 0
		for node: Node in host.world.find_children("*", "ResourceNode", true, false):
			if room.has_point(inverse * (node as Node3D).global_position):
				found += 1
				gut.p("seed %d: %s at %s" % [world_seed, node.name, inverse * (node as Node3D).global_position])
		assert_eq(found, 0, "seed %d" % world_seed)
		host.shutdown(false)
