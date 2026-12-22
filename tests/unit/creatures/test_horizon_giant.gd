extends NetTest
## The Cradleback: its line never enters the playable square, the host's schedule replicates and saves,
## animals stop for it, and a scanner reads it from across the map.

const KEY := "local:host"
const HALF := 320.0
## Foot reach either side of the body's middle, toes included (cradleback.py LEGS).
const FOOT_REACH := 78.0
const BODY_REACH := 205.0


func _cfg() -> HorizonGiantConfig:
	return load(HorizonGiant.CONFIG_PATH) as HorizonGiantConfig


func _solo() -> World:
	var host := await start_host({}, KEY, true)
	host.world.creatures.ai_enabled = false
	host.world.time_service.paused = true
	return host.world


func _mid_pass(w: World, close: bool, bearing: float = 0.0) -> HorizonGiant:
	var g := w.creatures.giant
	g.server_begin(close, bearing, 1)
	g.walk.start -= g.config.duration(close) * 0.5
	return g


func test_no_foot_ever_lands_inside_the_world() -> void:
	var cfg := _cfg()
	assert_gt(cfg.half_width, FOOT_REACH * cfg.scale)
	assert_gt(minf(cfg.clearance.x, cfg.clearance.y), cfg.half_width, "the clearance covers the body")
	var worst := INF
	for close: bool in [false, true]:
		for i in 48:
			var walk := GiantPass.create(0.0, close, TAU * i / 48.0, 1 if i % 2 == 0 else -1)
			for k in 41:
				var at := walk.position(cfg, HALF, cfg.duration(close) * k / 40.0)
				for side: float in [-cfg.half_width, 0.0, cfg.half_width]:
					for along: float in [-BODY_REACH * cfg.scale, 0.0, BODY_REACH * cfg.scale]:
						var p := at + walk.outward() * side + walk.heading() * along
						worst = minf(worst, maxf(absf(p.x), absf(p.z)) - HALF)
	assert_gt(worst, 0.0, "every point of it stays outside the square")


func test_the_map_is_the_size_the_path_expects() -> void:
	var w := await _solo()
	assert_eq(w.environment.get_world_size(), HALF * 2.0)
	assert_lt(_cfg().clearance.x + HALF * 1.5 + _cfg().length.x * 0.5, 2000.0, "inside the camera's far plane")


func test_pass_fades_in_and_out_and_times_its_sounds() -> void:
	var cfg := _cfg()
	var walk := GiantPass.create(100.0, false, 0.4, 1)
	var long := cfg.duration(false)
	assert_eq(walk.presence(cfg, 0.0), 0.0)
	assert_eq(walk.presence(cfg, long * 0.5), 1.0)
	assert_eq(walk.presence(cfg, long), 0.0)
	assert_eq(GiantPass.calls(cfg, 0.0), 0)
	assert_eq(GiantPass.calls(cfg, cfg.first_call_s), 1)
	assert_eq(GiantPass.calls(cfg, cfg.first_call_s + cfg.call_every_s), 2)
	assert_eq(GiantPass.steps(cfg, -5.0), 0)
	assert_eq(GiantPass.steps(cfg, cfg.gait_s), 6, "six feet, one landing each")
	assert_almost_eq(cfg.stride * cfg.scale, cfg.speed * cfg.gait_s, 0.1, "feet do not slide")


func test_bad_packets_and_saves_are_refused() -> void:
	assert_null(GiantPass.from_dict(null))
	assert_null(GiantPass.from_dict({}))
	assert_null(GiantPass.from_dict({"start": NAN, "bearing": 0.0, "side": 1}))
	assert_null(GiantPass.from_dict({"start": "x", "bearing": 0.0, "side": 1}))
	var back := GiantPass.from_dict(GiantPass.create(12.5, true, 1.25, -1).to_dict())
	assert_eq([back.start, back.close, back.side], [12.5, true, -1])
	assert_almost_eq(back.bearing, 1.25, 0.0001)


func test_schedule_opens_at_dusk_and_dawn_and_every_third_pass_is_close() -> void:
	var w := await _solo()
	var g := w.creatures.giant
	var day := w.time_service.config.day_length_s
	var starts: Array[bool] = []
	g.pass_started.connect(func(close: bool) -> void: starts.append(close))
	w.time_service.set_time(0.72)
	g._server_advance(10.0)
	assert_false(g.is_active(), "not on the first evening")
	assert_almost_eq(g.next_at, g.config.first_after_days * day, 0.01)
	w.time_service.day = 2
	w.time_service.set_time(0.5)
	g._server_advance(10.0)
	assert_false(g.is_active(), "not at noon")
	for i in 3:
		g.next_at = 0.0
		w.time_service.set_time(0.70)
		g._server_advance(10.0)
		assert_true(g.is_active())
		g.walk.start -= g.config.duration(g.walk.close) + 1.0
		g._server_advance(10.0)
		assert_false(g.is_active())
		assert_gt(g.next_at, g._clock() + day * 2.0)
	assert_eq(starts, [false, false, true] as Array[bool])
	assert_eq(g.sightings, 3)


func test_a_pass_nobody_was_awake_for_does_not_count() -> void:
	var w := await _solo()
	var g := _mid_pass(w, false)
	g.walk.start -= 5000.0
	g._server_advance(10.0)
	assert_false(g.is_active())
	assert_eq(g.sightings, 0)
	assert_lt(g.next_at, g._clock() + w.time_service.config.day_length_s)


func test_client_and_late_joiner_see_the_same_animal() -> void:
	var host := await start_host()
	host.world.creatures.ai_enabled = false
	var a := await join_client(host, "local:a")
	var g := host.world.creatures.giant
	g.server_begin(true, 0.7, -1)
	assert_true(await eventually(func() -> bool: return a.world.creatures.giant.is_active()))
	var b := await join_client(host, "local:b")
	assert_true(await eventually(func() -> bool: return b.world.creatures.giant.is_active()))
	for s: Session in [a, b]:
		var other := s.world.creatures.giant
		assert_eq(other.walk.to_dict(), g.walk.to_dict())
		assert_lt(other.ground_position().distance_to(g.ground_position()), 8.0)
	g._set_pass(null)
	assert_true(await eventually(func() -> bool: return not a.world.creatures.giant.is_active()))


func test_schedule_and_pass_survive_a_save() -> void:
	var w := await _solo()
	var g := _mid_pass(w, true, 0.3)
	g.sightings = 5
	g.next_at = 4321.0
	var data: Dictionary = JSON.parse_string(JSON.stringify(w.creatures.serialize()))
	var fresh := HorizonGiant.new()
	fresh.setup(w.creatures)
	fresh.deserialize(data["giant"])
	assert_eq([fresh.sightings, fresh.next_at], [5, 4321.0])
	assert_almost_eq(fresh.walk.start, g.walk.start, 0.01)
	fresh.deserialize(null)
	fresh.deserialize({"sightings": -4, "pass": {"start": "?"}})
	assert_eq(fresh.sightings, 0)
	assert_null(fresh.walk)
	fresh.free()


func test_animals_stop_and_listen_but_attackers_do_not() -> void:
	var w := await _solo()
	var spot := w.get_local_player().global_position + Vector3(60, 0, 0)
	var grazer := w.creatures.get_creature(w.creatures.server_spawn("drifter", spot))
	var stalker := w.creatures.get_creature(w.creatures.server_spawn("stalker", spot + Vector3(0, 0, 60)))
	var g := _mid_pass(w, false)
	g._host_calls = 0
	g._server_wildlife()
	for i in 6:
		grazer.server_step(0.1)
		stalker.server_step(0.1)
	assert_eq(grazer.anim, CreatureAI.Anim.ALERT)
	assert_false(grazer.is_moving())
	assert_false(stalker.is_moving())
	var to := CreatureAI.dir_xz(grazer.position, g.ground_position())
	assert_gt((-grazer.basis.z).dot(to), 0.99, "faces it")
	stalker.enter_state(CreatureAI.State.CHARGE)
	assert_false(stalker.brain.listens(stalker, g.ground_position()))
	w.creatures.server_damage(grazer.entity_id, 1.0, KEY)
	assert_eq(grazer._hush_t, 0.0, "a hurt animal runs at once")


func test_scan_from_across_the_map() -> void:
	var w := await _solo()
	var u := w.unlocks
	var id := HorizonGiant.SCANNABLE_ID
	var key := HorizonGiant.INSTANCE_KEY
	assert_not_null(Content.get_scannable(id))
	w.inventory.server_give(KEY, "scanner", 1)
	assert_eq(u.check_scan(KEY, id, key), "unknown instance", "nothing out there yet")
	var g := _mid_pass(w, false)
	assert_eq(u.check_scan(KEY, id, key), "scan not started")
	u.request_scan_begin(id, key)
	assert_eq(u.check_scan(KEY, id, key), "too fast")
	assert_eq(u.check_scan(KEY, "bio_stalker", key), "instance mismatch")
	u._scan_starts[KEY].msec -= 5000
	u.request_scan(id, key)
	assert_eq(u.get_scan_count(KEY, id), 1)
	var from := w.get_local_player().global_position
	var dir := from.direction_to(g.body_position())
	assert_true(g.looks_at(from, dir))
	assert_false(g.looks_at(from, -dir))
	assert_false(g.looks_at(from, dir.rotated(Vector3.UP, 0.6)))


func test_station_names_the_direction() -> void:
	assert_eq(HorizonGiant.compass_point(Vector3.FORWARD), "north")
	assert_eq(HorizonGiant.compass_point(Vector3.RIGHT), "east")
	assert_eq(HorizonGiant.compass_point(Vector3(-1, 0, 1)), "south-west")
	var w := await _solo()
	assert_eq(w.creatures.giant.report_from(Vector3.ZERO), "")
	_mid_pass(w, false, 0.0)
	assert_eq(w.creatures.giant.report_from(Vector3.ZERO), "Heavy footfalls to the south")
