extends NetTest
## What each ending leaves in the same world: the sites, their rules, saving, clients and late joiners.

const KEY := "local:host"
const CLIENT := "local:client"
const LATE := "local:late"


func _after(s: Session) -> AftermathService:
	return s.world.story.aftermath


## A world whose shared decision is `route`, with its sites standing.
func _ended(route: String, solo := true) -> Session:
	var host := await start_host({}, KEY, solo)
	host.world.creatures.ai_enabled = false
	host.world.time_service.paused = true
	host.world.story.server_grant_log(KEY, StoryService.ANSWER)
	if route == StoryService.RETURN:
		for id: String in StoryService.EVIDENCE:
			host.world.story.server_grant_log(KEY, id)
	assert_true(host.world.story.choose_route(route))
	_after(host).server_poll()
	return host


func _stand(s: Session, key: String, id: String) -> void:
	var at := AftermathView.target_position(_after(s), id)
	var site: Transform3D = _after(s).sites[AftermathView.TARGETS[id][0]]
	var out := at + (at - site.origin).normalized() * 0.5
	s.world.players.get_player_by_key(key).global_position = Vector3(out.x, s.world.get_height(out.x, out.z) + 0.4, out.z)


func _next_dawn(s: Session) -> void:
	s.world.time_service.day += 1
	_after(s).server_poll()


func _count(s: Session, key: String, item: String) -> int:
	return s.world.inventory.get_player_inventory(key).count_of(item)


func _use(s: Session, id: String, item := "") -> void:
	_stand(s, KEY, id)
	_after(s).request_use(id, item)


func test_nothing_happens_before_an_ending() -> void:
	var host := await start_host({}, KEY, true)
	_after(host).server_poll()
	assert_true(_after(host).sites.is_empty())
	assert_true(host.world.story.get_markers().is_empty() and host.world.story.wildlife().is_empty())
	assert_false(host.world.environment.heart_silent)


func test_sites_keep_clear_of_everything() -> void:
	for world_seed: int in [1234, 7, 99]:
		for route: String in StoryService.ROUTES:
			var host := await start_host({"seed": world_seed, "world_name": "%s%d" % [route, world_seed]}, KEY, true)
			var w := host.world
			w.story.route = route
			_after(host).server_poll()
			assert_eq(_after(host).sites.size(), (AftermathService.ROUTE_SITES[route] as Array).size(), "%s seed %d" % [route, world_seed])
			for c: Vector3 in w.story.story_circles():
				assert_true(w.environment.is_clear_for_decor(c.x, c.y, 0.0))
				assert_lt(StorySites.height_spread(w, c.x, c.y, c.z), 1.4)
				for id: int in w.gathering.get_node_ids():
					var p := w.gathering.get_node_position(id)
					assert_gt(Vector2(p.x - c.x, p.z - c.y).length(), c.z, "no node under a site")
				for r: Vector3 in w.environment.get_rock_zones():
					assert_gt(Vector2(r.x - c.x, r.y - c.y).length(), r.z + c.z - 0.01)
			host.shutdown(false)


func test_a_base_in_the_way_is_never_built_over_and_the_ground_is_kept() -> void:
	var host := await _ended(StoryService.LIFT)
	var w := host.world
	var first: Vector3 = _after(host).sites["landing"].origin
	assert_ne(w.building._protected_space("storage_crate", Transform3D(Basis(), first)), "", "no building on the landing")
	# The same decision again in a world whose base already stands there.
	_after(host).deserialize({})
	w.building.server_place("storage_crate", Transform3D(Basis(), first), KEY)
	_after(host).server_poll()
	var second: Vector3 = _after(host).sites["landing"].origin
	assert_gt(second.distance_to(first), StorySites.PIECE_GAP)


func test_lift_bench_works_overnight_and_better_when_fed() -> void:
	var host := await _ended(StoryService.LIFT)
	var after := _after(host)
	var w := host.world
	w.inventory.server_give(KEY, "iron_ore", 20)
	w.inventory.server_give(KEY, "ration_bar", 3)
	_use(host, "bin", "iron_ore")
	assert_eq(int(after.intake.get("iron_ore", 0)), 20)
	assert_eq(_count(host, KEY, "iron_ore"), 0)
	_next_dawn(host)
	assert_eq(int(after.outbox.get("iron_ingot", 0)), 20, "unfed: one for one")
	_use(host, "finished")
	assert_eq(_count(host, KEY, "iron_ingot"), 20)
	assert_true(after.outbox.is_empty())
	w.inventory.server_give(KEY, "iron_ore", 20)
	_use(host, "bin", "iron_ore")
	_use(host, "larder", "ration_bar")
	_use(host, "larder", "ration_bar")
	assert_eq(after.bowls, 2)
	_next_dawn(host)
	assert_eq(int(after.outbox.get("iron_ingot", 0)), 25)
	assert_eq(after.bowls, 0)


func test_lift_requests_are_checked() -> void:
	var host := await _ended(StoryService.LIFT)
	var after := _after(host)
	host.world.inventory.server_give(KEY, "iron_ore", 5)
	host.world.players.get_player_by_key(KEY).global_position = after.sites["landing"].origin + Vector3(40, 0, 0)
	after.request_use("bin", "iron_ore")
	assert_true(after.intake.is_empty(), "too far away")
	_use(host, "bin", "stone")
	after.request_use("nonsense_id")
	_use(host, "bin", "quartz")
	_use(host, "larder", "iron_ore")
	assert_true(after.intake.is_empty())
	assert_eq(after.bowls, 0)
	host.world.inventory.server_give(KEY, "iron_ore", 200)
	_use(host, "bin", "iron_ore")
	assert_eq(after.intake_count(), after.config.intake_cap)


func test_lift_stills_the_ground_and_the_tray_brings_the_herds_back() -> void:
	var host := await _ended(StoryService.LIFT)
	var w := host.world
	var grazer := Content.get_creature("lantern_grazer")
	var env := w.environment
	assert_true(env.heart_silent)
	assert_eq(env.pulse_strength_at(env.get_heartbeat_origin()), 0.0)
	assert_eq(w.creatures.alive_cap(grazer, 1), 3)
	var ids := w.creatures.server_spawn_group(grazer, env.get_spawn_point(), 3)
	assert_gt(ids, 0)
	for c: Node3D in w.creatures.get_creature_nodes():
		assert_ne((c as Creature).nest_slot, 1, "no young ones")
	var after := _after(host)
	for day in after.config.egg_days:
		assert_false(after.hatched)
		w.inventory.server_give(KEY, "water_pouch", 2)
		var had := _count(host, KEY, "water_pouch")
		_use(host, "tray", "water_pouch")
		_use(host, "tray", "water_pouch")
		assert_eq(_count(host, KEY, "water_pouch"), had - 1, "once a day")
		_next_dawn(host)
	assert_true(after.hatched)
	assert_eq(w.creatures.alive_cap(grazer, 1), int(grazer.spawn["max_alive"]))
	assert_true(env.heart_silent, "the pumps stay off")


func test_garden_parcels_wishes_and_bolder_herds() -> void:
	var host := await _ended(StoryService.GARDEN)
	var w := host.world
	var after := _after(host)
	assert_false(w.environment.heart_silent)
	_use(host, "basket")
	assert_eq(_count(host, KEY, "tomato_seed"), 3)
	assert_eq(after.parcels_waiting, 0)
	var seeds := _count(host, KEY, "tomato_seed")
	_use(host, "basket")
	assert_eq(_count(host, KEY, "tomato_seed"), seeds, "one basket a day")
	var want: Array = after.current_wish()
	_use(host, "hook")
	assert_false(after.wish_sent, "nothing to send")
	w.inventory.server_give(KEY, str(want[0]), int(want[1]))
	_use(host, "hook")
	assert_true(after.wish_sent)
	_next_dawn(host)
	assert_eq(after.wish, 1)
	_use(host, "basket")
	for item: String in want[2]:
		assert_gte(_count(host, KEY, item), int(want[2][item]), item)
	var grazer := Content.get_creature("lantern_grazer")
	assert_eq(w.creatures.alive_cap(grazer, 1), int(grazer.spawn["max_alive"]) + 3)
	assert_eq(w.creatures.alive_cap(Content.get_creature("stalker"), 1), 3)
	assert_true((w.creatures.spawn_rule(grazer)["biomes"] as Array).has("grove"))
	assert_false((grazer.spawn["biomes"] as Array).has("grove"), "the def itself is untouched")
	assert_lt(float(w.creatures.temper(grazer)["panic_range"]), float(grazer.params["panic_range"]))


func test_absent_days_are_capped() -> void:
	var host := await _ended(StoryService.GARDEN)
	host.world.time_service.day += 40
	_after(host).server_poll()
	assert_eq(_after(host).parcels_waiting, _after(host).config.parcels_waiting)


func test_second_car_carries_everyone_in_it_once_per_beat() -> void:
	var host := await _ended(StoryService.RETURN)
	var after := _after(host)
	var w := host.world
	var p := w.players.get_player_by_key(KEY)
	assert_eq(after.sites.size(), 2)
	p.global_position = after.sites["ring"] * Vector3(0.4, 0.6, 0.6)
	after.request_use("lever_ring")
	assert_true(await eventually(func() -> bool: return after.car_at == "cave", 3.0))
	await wait_physics_frames(3)
	assert_true(AftermathView.in_car(after.sites["cave"].affine_inverse() * p.global_position, 0.2), "rode along")
	after.request_use("lever_cave")
	await wait_seconds(after.config.ride_fade_s + 0.3)
	assert_eq(after.car_at, "cave", "the counterweight is still filling")
	w.time_service.set_time(w.time_service.time_of_day + (after.config.refill_s + 1.0) / w.time_service.config.day_length_s)
	await wait_process_frames(3)
	assert_eq(after.tank_fill(), 1.0)
	# From the far platform it is called back, empty.
	_stand(host, KEY, "call_ring")
	var here := p.global_position
	after.request_use("call_ring")
	assert_true(await eventually(func() -> bool: return after.car_at == "ring", 3.0))
	assert_lt(p.global_position.distance_to(here), 2.0)


func test_saves_and_saves_from_before() -> void:
	var host := await _ended(StoryService.LIFT)
	var story := host.world.story
	var after := _after(host)
	after.intake = {"iron_ore": 4}
	after.bowls = 3
	after.egg_days = 2
	var at := after.sites["landing"].origin
	var saved: Dictionary = JSON.parse_string(JSON.stringify(story.serialize()))
	story.deserialize({})
	assert_true(after.sites.is_empty())
	assert_false(host.world.environment.heart_silent, "a world without an ending has its beat back")
	story.deserialize(saved)
	assert_almost_eq(after.sites["landing"].origin, at, Vector3.ONE * 0.01)
	assert_eq([after.intake, after.bowls, after.egg_days], [{"iron_ore": 4}, 3, 2])
	# A save whose ending was chosen before any of this existed.
	saved.erase(StoryService.SAVE_AFTERMATH)
	story.deserialize(saved)
	assert_true(after.sites.is_empty())
	after.server_poll()
	assert_true(after.sites.has("landing"), "it starts when the world is next played")
	assert_true(host.world.environment.heart_silent)
	# Damaged data never breaks loading.
	after.deserialize({"sites": {"landing": [1, "x"], "bogus": [0, 0, 0, 0]}, "intake": [3], "outbox": {"nope": 5}, "bowls": 999, "wish": -4})
	assert_true(after.sites.is_empty() and after.outbox.is_empty())
	assert_eq(after.bowls, after.config.bowls)


func test_client_and_late_joiner_live_in_the_same_aftermath() -> void:
	var host := await _ended(StoryService.LIFT, false)
	var client := await join_client(host)
	assert_true(await eventually(func() -> bool: return _after(client).sites.has("landing"), 5.0))
	assert_almost_eq(_after(client).sites["landing"].origin, _after(host).sites["landing"].origin, Vector3.ONE * 0.01)
	assert_true(client.world.environment.heart_silent)
	assert_not_null(client.world.get_node_or_null("Aftermath/Sites/landing/Bench/Solid"), "solid for the client too")
	# The client feeds the crew through the same requests.
	host.world.inventory.server_give(CLIENT, "copper_ore", 7)
	var at := AftermathView.target_position(_after(client), "bin")
	host.world.players.server_teleport(CLIENT, at + Vector3(0, 0.6, 0) + (at - _after(host).sites["landing"].origin).normalized())
	assert_true(await eventually(func() -> bool:
		return host.world.players.get_player_by_key(CLIENT).global_position.distance_to(at) < 3.0, 5.0))
	_after(client).request_use("bin", "copper_ore")
	assert_true(await eventually(func() -> bool: return int(_after(client).intake.get("copper_ore", 0)) == 7, 5.0))
	_after(host).bowls = 4
	_next_dawn(host)
	assert_true(await eventually(func() -> bool: return int(_after(client).outbox.get("copper_ingot", 0)) == 9, 5.0))
	var late := await join_client(host, LATE)
	assert_true(await eventually(func() -> bool: return int(_after(late).outbox.get("copper_ingot", 0)) == 9, 5.0))
	assert_eq(late.world.story.route, StoryService.LIFT)
	assert_true(late.world.environment.heart_silent)
	assert_eq(late.world.story.get_markers().size(), 1)


func test_the_car_takes_a_friend_along() -> void:
	var host := await _ended(StoryService.RETURN, false)
	var client := await join_client(host)
	assert_true(await eventually(func() -> bool: return _after(client).sites.size() == 2, 5.0))
	var ring: Transform3D = _after(host).sites["ring"]
	host.world.players.get_player_by_key(KEY).global_position = ring * Vector3(0.6, 0.6, 0.6)
	host.world.players.server_teleport(CLIENT, ring * Vector3(-0.6, 0.6, 0.0))
	assert_true(await eventually(func() -> bool:
		return AftermathView.in_car(ring.affine_inverse() * host.world.players.get_player_by_key(CLIENT).global_position), 5.0))
	_after(client).request_use("lever_ring")
	assert_true(await eventually(func() -> bool: return _after(client).car_at == "cave", 5.0))
	var cave: Transform3D = _after(host).sites["cave"]
	for s: Session in [host, client]:
		assert_true(await eventually(func() -> bool:
			return AftermathView.in_car(cave.affine_inverse() * s.world.get_local_player().global_position, 0.3), 5.0))
	var late := await join_client(host, LATE)
	assert_true(await eventually(func() -> bool: return _after(late).car_at == "cave" and _after(late).sites.size() == 2, 5.0))


func test_giants_walk_round_story_ground() -> void:
	var host := await start_host({}, KEY, true)
	var w := host.world
	w.creatures.ai_enabled = false
	w.story.route = StoryService.GARDEN
	w.story.aftermath.server_poll()
	var at := w.story.aftermath.sites["overflow"].origin
	var giant := w.creatures.get_creature(w.creatures.server_spawn("moss_leviathan", at + Vector3(20, 0, 0)))
	assert_false(giant.can_stand(at + Vector3(4, 0, 0)))
	assert_true(giant.can_stand(at + Vector3(19, 0, 0)))
	giant.position = at + Vector3(2, 0, 0)
	assert_true(giant.can_stand(at + Vector3(3, 0, 0)), "but never stuck")
