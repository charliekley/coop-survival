extends VehicleTest
## Random and hostile driving over several worlds and every biome: a vehicle never ends under the ground, off
## the map, inside something it cannot leave, or with invalid numbers. Frame times jump between 60 and 8 fps.

const KEY := "local:host"
const SEEDS: Array[int] = [1234, 7, 424242]
const STARTS: PackedStringArray = ["crash_site", "grove", "ore_field", "cave", "pod", "aft_section"]
const SECONDS := 45.0
const FRAMES: PackedFloat32Array = [1.0 / 60.0, 1.0 / 60.0, 1.0 / 30.0, 1.0 / 15.0, 0.12, 0.6]


func _sim(piece: String, seed_value: int) -> void:
	var host := await start_host({"seed": seed_value}, KEY, true)
	var w := host.world
	w.creatures.ai_enabled = false
	w.power.auto_tick = false
	var v := await place_vehicle(host, piece, w.environment.get_poi("crash_site") + Vector3(25, 0, 25))
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var reached := 0.0
	var seen: Dictionary = {}
	for start: String in STARTS:
		var from := w.environment.get_poi(start)
		var spot := w.power.vehicles.find_spot(v, from, 0.0)
		assert_true(spot.origin.is_finite(), "a clear spot near %s" % start)
		w.power.vehicles.server_unseat(KEY)
		w.power.vehicles.server_jump(v, spot.origin, rng.randf_range(-PI, PI))
		put_player(host, KEY, spot.origin)
		assert_eq(w.power.vehicles.server_seat(KEY, v.entity_id), "")
		v.autopilot = true
		v.set_charge(1.0)
		var t := 0.0
		var change := 0.0
		var throttle := 1.0
		var turn := 0.0
		var home := v.motor.position
		while t < SECONDS:
			var dt := FRAMES[rng.randi() % FRAMES.size()]
			change -= dt
			if change <= 0.0:
				change = rng.randf_range(0.5, 3.0)
				throttle = 1.0 if rng.randf() < 0.8 else -1.0
				turn = rng.randf_range(-1.0, 1.0) if rng.randf() < 0.6 else 0.0
				if v.motor.ground_speed() < 0.5:
					throttle = -throttle
			v.drive(throttle, turn, rng.randf() < 0.3, rng.randf() < 0.05)
			v.set_charge(1.0)
			v._physics_process(dt)
			t += dt
			var bad := problem(v)
			if bad != "":
				fail_test("%s seed %d from %s: %s" % [piece, seed_value, start, bad])
				return
			seen[w.environment.get_biome_id(v.motor.position.x, v.motor.position.z)] = true
			reached = maxf(reached, home.distance_to(v.motor.position))
		var out := w.power.vehicles.find_exit(v, 0)
		assert_true(out.is_finite() and v.probe.can_stand(out), "room to get out near %s" % start)
	# Straight at the edge of the world, full speed, in four directions.
	for yaw: float in [0.0, PI * 0.5, PI, -PI * 0.5]:
		var dir := Vector3(-sin(yaw), 0, -cos(yaw))
		var near := w.power.vehicles.find_spot(v, dir * (v.probe.half_map - 60.0), 0.0)
		if not near.origin.is_finite():
			continue
		w.power.vehicles.server_jump(v, near.origin, yaw)
		for i in 900:
			v.drive(1.0, sin(i * 0.05) * 0.4, true)
			v._physics_process(1.0 / 30.0)
			var bad := problem(v)
			if bad != "":
				fail_test("%s seed %d at the edge: %s" % [piece, seed_value, bad])
				return
	assert_gt(reached, 60.0 if piece == "scout" else 25.0, "gets somewhere")
	gut.p("%s seed %d: furthest %.0f m, biomes %s" % [piece, seed_value, reached, seen.keys()])
	assert_gt(seen.size(), 2, "crossed several biomes: %s" % [seen.keys()])


func test_scout_seed_a() -> void:
	await _sim("scout", SEEDS[0])


func test_scout_seed_b() -> void:
	await _sim("scout", SEEDS[1])


func test_scout_seed_c() -> void:
	await _sim("scout", SEEDS[2])


## Slope behaviour on made-up ground: climbs hills, slides off cliffs.
func test_climbs_hills_and_slides_off_cliffs() -> void:
	var host := await start_host({}, KEY, true)
	var v := await place_vehicle(host, "scout", host.world.environment.get_poi("crash_site") + Vector3(25, 0, 25))
	var probe := v.probe
	var n := 201
	probe._grid = n
	probe._cell = 2.0
	probe.half_map = 200.0
	for body: Node in [host.world.environment.find_child("TerrainBody", true, false)]:
		(body as CollisionObject3D).collision_layer = 0
	for degrees: float in [25.0, 35.0, 55.0, 75.0]:
		var heights := PackedFloat32Array()
		heights.resize(n * n)
		for z in n:
			for x in n:
				# Uphill towards -Z from the middle, high in the air so nothing real is in the way.
				heights[z * n + x] = 200.0 + maxf(0.0, 100.0 - z) * 2.0 * tan(deg_to_rad(degrees))
		probe._heights = heights
		v.motor.place(Vector3(0, 200.0, 12.0), 0.0)
		v.motor.throttle = 1.0
		for i in 240:
			v.motor.step(1.0 / 60.0)
		var height := v.motor.position.y - 200.0
		if degrees <= 35.0:
			assert_gt(height, 6.0, "climbs %d degrees" % int(degrees))
		else:
			assert_lt(height, 7.0, "does not climb %d degrees" % int(degrees))
		if degrees > 60.0:
			v.motor.place(Vector3(0, 200.0 + 20.0 * tan(deg_to_rad(degrees)), -20.0), 0.0)
			v.motor.throttle = 1.0
			var top := v.motor.position.y
			for i in 240:
				v.motor.step(1.0 / 60.0)
			assert_lt(v.motor.position.y, top - 10.0, "slides back down")
