extends NetTest
## Multiplayer creature tests: replication, stalker attacks, combat/loot, shelter, dawn, persistence.

const FAR_POS := Vector3(60, 0, 60)


func _setup_pair() -> Array:
	var host := await start_host()
	host.world.creatures.ai_enabled = false
	host.world.creatures.attack_cooldown = 0.0
	var client := await join_client(host)
	return [host, client]


func _server_player(host: Session, key: String) -> Player:
	return host.world.players.get_player_by_key(key)


## Move the client's player to `pos` and wait until the server sees it there.
func _move_client_player(host: Session, client: Session, pos: Vector3) -> Player:
	var key := client_key(client)
	var target := Vector3(pos.x, host.world.get_height(pos.x, pos.z) + 1.0, pos.z)
	client.world.players.get_local_player().teleport(target)
	await eventually(func() -> bool:
		var p := _server_player(host, key)
		return p != null and Vector2(p.global_position.x - target.x, p.global_position.z - target.z).length() < 1.5)
	return _server_player(host, key)


func _step(c: Creature, seconds: float, dt: float = 0.1) -> void:
	var t := 0.0
	while t < seconds and is_instance_valid(c) and not c.is_queued_for_deletion():
		c.server_step(dt)
		t += dt


## Steps like _step and records {"states": {state: true}, "anims": {anim: true}, "closest": flat distance to `to`}.
func _step_watch(c: Creature, seconds: float, to: Vector3, dt: float = 0.1) -> Dictionary:
	var out := {"states": {}, "anims": {}, "closest": INF}
	var t := 0.0
	while t < seconds and is_instance_valid(c) and not c.is_queued_for_deletion():
		c.server_step(dt)
		t += dt
		out["states"][c.state] = true
		out["anims"][c.anim] = true
		out["closest"] = minf(float(out["closest"]), CreatureAI.flat_dist(c.position, to))
	return out


func test_creature_replicates_to_client() -> void:
	var pair := await _setup_pair()
	var host: Session = pair[0]
	var client: Session = pair[1]
	var id := host.world.creatures.server_spawn("drifter", Vector3(20, 0, 20))
	assert_gt(id, 0)
	assert_true(await eventually(func() -> bool: return client.world.creatures.get_creature(id) != null), "client sees creature")
	var sc := host.world.creatures.get_creature(id)
	sc.position += Vector3(5, 0, 0)
	sc.net_pos = sc.position
	var cc := client.world.creatures.get_creature(id)
	assert_eq(cc.name, "C%d" % id)
	assert_true(await eventually(func() -> bool: return cc.global_position.distance_to(sc.position) < 0.5), "client position follows server")
	assert_eq(client.world.creatures.get_creature_nodes().size(), 1)


func test_stalker_bites_player_at_night() -> void:
	var pair := await _setup_pair()
	var host: Session = pair[0]
	var client: Session = pair[1]
	host.world.time_service.set_time(0.0)
	var key := client_key(client)
	var player := await _move_client_player(host, client, FAR_POS)
	var hits: Array = []
	host.world.creatures.creature_attacked.connect(func(_id: int, k: String, amount: float) -> void: hits.append([k, amount]))
	var id := host.world.creatures.server_spawn("stalker", player.global_position + Vector3(8, 0, 0))
	var c := host.world.creatures.get_creature(id)
	var seen := _step_watch(c, 15.0, player.global_position)
	assert_gt(hits.size(), 0, "stalker bit")
	assert_eq(hits[0][0], key)
	assert_eq(hits[0][1], 15.0)
	assert_true(seen["states"].has(CreatureAI.State.POUNCE), "the bite comes with a pounce")
	assert_true(seen["anims"].has(CreatureAI.Anim.STALK), "it crept up crouched")
	assert_lt(float(seen["closest"]), 2.5, "closed in")


func test_stalker_ignores_sheltered_player() -> void:
	var pair := await _setup_pair()
	var host: Session = pair[0]
	var client: Session = pair[1]
	host.world.time_service.set_time(0.0)
	var player := await _move_client_player(host, client, FAR_POS)
	var center := player.global_position
	host.world.register_shelter_provider(func(pos: Vector3) -> bool: return CreatureAI.flat_dist(pos, center) < 6.0)
	var hits: Array = []
	host.world.creatures.creature_attacked.connect(func(_id: int, k: String, _a: float) -> void: hits.append(k))
	var id := host.world.creatures.server_spawn("stalker", center + Vector3(8, 0, 0))
	var c := host.world.creatures.get_creature(id)
	_step(c, 20.0)
	assert_eq(hits.size(), 0, "no bites on a sheltered player")
	assert_gt(CreatureAI.flat_dist(c.position, center), 6.0, "never entered the shelter")


func test_stalker_stays_out_of_glow_lamp_light() -> void:
	var pair := await _setup_pair()
	var host: Session = pair[0]
	var client: Session = pair[1]
	host.world.time_service.set_time(0.0)
	var player := await _move_client_player(host, client, FAR_POS)
	var center := player.global_position
	var lamp := host.world.building.server_place("glow_lamp", Transform3D(Basis.IDENTITY,
		Vector3(center.x, host.world.get_height(center.x, center.z), center.z)), client_key(client))
	assert_ne(lamp, 0, "lamp placed")
	assert_true(host.world.is_lit(center), "lamp lights the player")
	assert_true(client.world.is_lit(center) or await eventually(func() -> bool: return client.world.is_lit(center), 5.0),
		"client agrees it is lit")
	var hits: Array = []
	host.world.creatures.creature_attacked.connect(func(_id: int, k: String, _a: float) -> void: hits.append(k))
	var radius := host.world.building.config.lamp_radius
	var id := host.world.creatures.server_spawn("stalker", center + Vector3(radius + 2.0, 0, 0))
	var c := host.world.creatures.get_creature(id)
	_step(c, 20.0)
	assert_eq(hits.size(), 0, "no bites inside the lamp light")
	assert_gt(CreatureAI.flat_dist(c.position, center), radius - 0.5, "never entered the light")


func test_client_kills_drifter_and_gets_drops() -> void:
	var pair := await _setup_pair()
	var host: Session = pair[0]
	var client: Session = pair[1]
	var key := client_key(client)
	var player := await _move_client_player(host, client, FAR_POS)
	host.world.inventory.server_give(key, "survival_knife", 1)
	var died: Array = []
	host.world.creatures.creature_died.connect(func(id: int, cid: String) -> void: died.append([id, cid]))
	var id := host.world.creatures.server_spawn("drifter", player.global_position + Vector3(1.5, 0, 0))
	assert_true(await eventually(func() -> bool: return client.world.creatures.get_creature(id) != null))
	var before := host.world.inventory.get_player_inventory(key).count_of("plant_fiber")
	for i in 5:
		client.world.creatures.request_attack(id, "survival_knife")
		await wait_physics_frames(4)
	assert_eq(died.size(), 1, "died once")
	assert_eq(died[0][1], "drifter")
	var inv := host.world.inventory.get_player_inventory(key)
	assert_eq(inv.count_of("plant_fiber") - before, 2)
	assert_gte(inv.count_of("resin"), 1)
	assert_eq(inv.count_of("drifter_meat"), 2, "drifters are worth hunting: meat")
	# Dead creature is freed (death anim, then despawn).
	_step(host.world.creatures.get_creature(id), 2.0)
	assert_true(await eventually(func() -> bool: return client.world.creatures.get_creature(id) == null), "removed on client")


func test_attack_validation() -> void:
	var pair := await _setup_pair()
	var host: Session = pair[0]
	var client: Session = pair[1]
	var key := client_key(client)
	var player := await _move_client_player(host, client, FAR_POS)
	# Too far away: rejected.
	var far_id := host.world.creatures.server_spawn("drifter", player.global_position + Vector3(10, 0, 0))
	assert_true(await eventually(func() -> bool: return client.world.creatures.get_creature(far_id) != null))
	client.world.creatures.request_attack(far_id, "")
	await wait_physics_frames(5)
	assert_eq(host.world.creatures.get_creature(far_id).health, 40.0, "out of reach")
	# Item the player does not have: rejected. Fists: 2 damage.
	var id := host.world.creatures.server_spawn("drifter", player.global_position + Vector3(1.5, 0, 0))
	assert_true(await eventually(func() -> bool: return client.world.creatures.get_creature(id) != null))
	client.world.creatures.request_attack(id, "pickaxe_not_owned")
	await wait_physics_frames(5)
	assert_eq(host.world.creatures.get_creature(id).health, 40.0, "unowned item")
	client.world.creatures.request_attack(id, "")
	await wait_physics_frames(5)
	assert_eq(host.world.creatures.get_creature(id).health, 38.0, "fists do 2")
	# Cooldown between hits: the previous hit was just now, so a 5 s cooldown blocks the next one.
	host.world.creatures.attack_cooldown = 5.0
	client.world.creatures.request_attack(id, "")
	await wait_physics_frames(5)
	assert_eq(host.world.creatures.get_creature(id).health, 38.0, "blocked by cooldown")
	host.world.creatures.attack_cooldown = 0.0
	client.world.creatures.request_attack(id, "")
	await wait_physics_frames(5)
	assert_eq(host.world.creatures.get_creature(id).health, 36.0, "allowed without cooldown")
	assert_ne(key, "")


func test_drifter_flees_when_hit() -> void:
	var pair := await _setup_pair()
	var host: Session = pair[0]
	var client: Session = pair[1]
	var key := client_key(client)
	var player := await _move_client_player(host, client, FAR_POS)
	var id := host.world.creatures.server_spawn("drifter", player.global_position + Vector3(2.0, 0, 0))
	var c := host.world.creatures.get_creature(id)
	var d0 := CreatureAI.flat_dist(c.position, player.global_position)
	host.world.creatures.server_damage(id, 2.0, key)
	_step(c, 3.0)
	assert_gt(CreatureAI.flat_dist(c.position, player.global_position), d0 + 3.0, "ran away")


func test_director_spawns_stalkers_at_night_only() -> void:
	var pair := await _setup_pair()
	var host: Session = pair[0]
	var client: Session = pair[1]
	var player := await _move_client_player(host, client, FAR_POS)
	host.world.time_service.set_time(0.5)
	host.world.creatures.server_director_tick()
	var day_stalkers := 0
	for c in host.world.creatures.get_creature_nodes():
		if (c as Creature).def.id == "stalker":
			day_stalkers += 1
	assert_eq(day_stalkers, 0, "no stalkers by day")
	host.world.time_service.set_time(0.0)
	for i in 5:
		host.world.creatures.server_director_tick()
	var stalkers: Array[Creature] = []
	for c in host.world.creatures.get_creature_nodes():
		if (c as Creature).def.id == "stalker":
			stalkers.append(c)
	assert_gt(stalkers.size(), 0)
	assert_lte(stalkers.size(), 2, "cap of 2 for two players")
	for s in stalkers:
		for p in host.world.players.get_all_players():
			assert_gte(CreatureAI.flat_dist(s.position, p.global_position), 29.0, "spawned away from players")
	assert_not_null(player)


func test_stalkers_retreat_and_despawn_at_dawn() -> void:
	var pair := await _setup_pair()
	var host: Session = pair[0]
	var client: Session = pair[1]
	host.world.time_service.set_time(0.0)
	var player := await _move_client_player(host, client, FAR_POS)
	var id := host.world.creatures.server_spawn("stalker", player.global_position + Vector3(20, 0, 0))
	var c := host.world.creatures.get_creature(id)
	_step(c, 1.0)
	host.world.time_service.set_time(0.5)
	_step(c, 2.0)
	assert_eq(c.state, CreatureAI.State.RETREAT)
	_step(c, 10.0)
	assert_true(await eventually(func() -> bool: return host.world.creatures.get_creature(id) == null), "stalker gone")
	assert_eq(host.world.creatures.get_creature_nodes().size(), 0)


func test_far_creatures_despawn() -> void:
	var pair := await _setup_pair()
	var host: Session = pair[0]
	var client: Session = pair[1]
	await _move_client_player(host, client, FAR_POS)
	var id := host.world.creatures.server_spawn("drifter", Vector3(-250, 0, -250))
	host.world.creatures.server_director_tick()
	assert_true(await eventually(func() -> bool: return host.world.creatures.get_creature(id) == null))


func test_drifters_persist_stalkers_do_not() -> void:
	var host := await start_host()
	host.world.creatures.ai_enabled = false
	var did := host.world.creatures.server_spawn("drifter", Vector3(30, 0, 30))
	host.world.creatures.server_spawn("stalker", Vector3(-30, 0, 30))
	host.world.creatures.server_damage(did, 10.0, "")
	assert_eq(host.world.save_service.save_now(), OK)
	host.shutdown(false)
	await wait_physics_frames(5)
	var host2 := await start_host({"new": false})
	host2.world.creatures.ai_enabled = false
	var nodes := host2.world.creatures.get_creature_nodes()
	assert_eq(nodes.size(), 1, "only the drifter came back")
	var c := nodes[0] as Creature
	assert_eq(c.def.id, "drifter")
	assert_eq(c.entity_id, did)
	assert_almost_eq(c.health, 30.0, 0.01)
	assert_almost_eq(c.position.x, 30.0, 0.5)


func test_wreck_crawler_bites_by_day_near_its_nest() -> void:
	var pair := await _setup_pair()
	var host: Session = pair[0]
	var client: Session = pair[1]
	host.world.time_service.set_time(0.5)
	var player := await _move_client_player(host, client, FAR_POS)
	var hits: Array = []
	host.world.creatures.creature_attacked.connect(func(_id: int, k: String, _a: float) -> void: hits.append(k))
	var id := host.world.creatures.server_spawn("wreck_crawler", player.global_position + Vector3(6, 0, 0))
	_step(host.world.creatures.get_creature(id), 12.0)
	assert_gt(hits.size(), 0, "crawler attacks in daylight")


func test_wreck_crawler_ignores_players_outside_its_leash() -> void:
	var pair := await _setup_pair()
	var host: Session = pair[0]
	var client: Session = pair[1]
	host.world.time_service.set_time(0.5)
	var player := await _move_client_player(host, client, FAR_POS)
	var hits: Array = []
	host.world.creatures.creature_attacked.connect(func(_id: int, k: String, _a: float) -> void: hits.append(k))
	var id := host.world.creatures.server_spawn("wreck_crawler", player.global_position + Vector3(5, 0, 0))
	var c := host.world.creatures.get_creature(id)
	c.home = player.global_position + Vector3(80, 0, 0)
	_step(c, 10.0)
	assert_eq(hits.size(), 0, "player is off its turf")


func test_director_spawns_wreck_crawlers_only_at_the_aft_section() -> void:
	var pair := await _setup_pair()
	var host: Session = pair[0]
	var client: Session = pair[1]
	host.world.time_service.set_time(0.5)
	await _move_client_player(host, client, FAR_POS)
	for i in 5:
		host.world.creatures.server_director_tick()
	var crawlers := func() -> Array[Creature]:
		var out: Array[Creature] = []
		for c in host.world.creatures.get_creature_nodes():
			if (c as Creature).def.id == "wreck_crawler":
				out.append(c)
		return out
	assert_eq((crawlers.call() as Array).size(), 0, "none while nobody is near the wreck")
	var aft := host.world.environment.get_poi("aft_section")
	await _move_client_player(host, client, aft + Vector3(0, 0, 45))
	for i in 10:
		host.world.creatures.server_director_tick()
	var found: Array[Creature] = crawlers.call()
	assert_gt(found.size(), 0, "crawlers nest at the wreck")
	assert_lte(found.size(), 2)
	for c: Creature in found:
		assert_lt(CreatureAI.flat_dist(c.position, aft), 15.0, "spawned at the wreck")


func test_dust_storm_brings_out_stalkers_by_day() -> void:
	var pair := await _setup_pair()
	var host: Session = pair[0]
	var client: Session = pair[1]
	await _move_client_player(host, client, FAR_POS)
	host.world.time_service.set_time(0.5)
	assert_false(host.world.creatures.is_hunting_time())
	host.world.time_service.server_set_storm(StormCycle.Phase.STORM)
	assert_true(host.world.creatures.is_hunting_time(), "storm counts as hunting time")
	for i in 5:
		host.world.creatures.server_director_tick()
	var stalkers := 0
	for c in host.world.creatures.get_creature_nodes():
		if (c as Creature).def.id == "stalker":
			stalkers += 1
	assert_gt(stalkers, 0, "stalkers come out in the dust")
	host.world.time_service.server_set_storm(StormCycle.Phase.CLEAR)


func test_stalker_uses_rigged_model() -> void:
	var vis := CreatureVisuals.new()
	var node := vis.build("night_predator", 0.0)
	add_child_autofree(node)
	assert_true(vis.has_model(), "stalker loads assets/models/creatures/stalker.glb")
	var skel := node.find_children("*", "Skeleton3D", true, false).front() as Skeleton3D
	assert_not_null(skel, "the model is skinned")
	for bone: String in ["Head", "Tail0", "Leg0_Upper", "Leg0_Lower"]:
		assert_gt(skel.find_bone(bone), -1, "bone %s" % bone)
	var legs := 0
	while skel.find_bone("Leg%d_Upper" % legs) >= 0:
		legs += 1
	assert_gte(legs, 4, "legs found from the mesh")
	for i in 40:
		vis.animate(0.1 * i, CreatureAI.Anim.ATTACK, 1.0, 0.0, 0.0)
	assert_gt(vis.get_head_angle(), 0.2, "head lunges to bite")
	for i in 20:
		node.position.z -= 0.12
		vis.animate(4.0 + 0.016 * i, CreatureAI.Anim.RUN, 1.0, 0.0, 0.0, 0.016)
	assert_gt(vis.get_bone_offset("Leg0_Upper") + vis.get_bone_offset("Leg1_Upper"), 0.05, "legs move when running")
	var mi := node.find_children("*", "MeshInstance3D", true, false).front() as MeshInstance3D
	var mat := mi.get_surface_override_material(0) as StandardMaterial3D
	assert_not_null(mat.emission_texture, "spines glow from the emission map")
	vis.animate(0.5, CreatureAI.Anim.IDLE, 1.0, 1.0, 0.0)
	assert_gt(mat.emission.r, 0.1, "hit flash tints the emission")
