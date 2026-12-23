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
	assert_gt(reached, 40.0 if piece == "scout" else 20.0, "gets somewhere")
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


## A plain driver (steer at the goal, back off when stuck) gets from the crash site to the far places.
func _errands(piece: String, seed_value: int, seconds: float) -> int:
	var host := await start_host({"seed": seed_value}, KEY, true)
	var w := host.world
	w.creatures.ai_enabled = false
	var v := await place_vehicle(host, piece, w.environment.get_poi("crash_site") + Vector3(25, 0, 25))
	var svc := w.power.vehicles
	var arrived := 0
	for goal: String in ["grove", "ore_field", "cave", "aft_section"]:
		svc.server_unseat(KEY)
		var start := svc.find_spot(v, w.environment.get_poi("crash_site") + Vector3(20, 0, 20), 0.0)
		var to := w.environment.get_poi(goal)
		svc.server_jump(v, start.origin, atan2(start.origin.x - to.x, start.origin.z - to.z))
		put_player(host, KEY, start.origin)
		svc.server_seat(KEY, v.entity_id)
		v.autopilot = true
		var t := 0.0
		var stuck := 0.0
		var backing := 0.0
		var side := 1.0
		var look := 0.0
		var heading := v.motor.yaw
		var whole := Vector2(start.origin.x - to.x, start.origin.z - to.z).length()
		var left := whole
		while t < seconds and left > 18.0:
			var d := to - v.motor.position
			left = Vector2(d.x, d.z).length()
			var off := wrapf(atan2(-d.x, -d.z) - v.motor.yaw, -PI, PI)
			if backing > 0.0:
				backing -= 1.0 / 60.0
				v.drive(-1.0 if backing > 1.2 else 1.0, side if backing > 1.2 else -side)
			else:
				look -= 1.0 / 60.0
				if look <= 0.0:
					look = 0.25
					heading = _open_heading(v, v.motor.yaw + off, side)
				var aim := wrapf(heading - v.motor.yaw, -PI, PI)
				v.drive(1.0 if absf(aim) < 0.7 or v.motor.ground_speed() < 5.0 else 0.3, clampf(-aim * 2.0, -1.0, 1.0))
				stuck = stuck + 1.0 / 60.0 if v.motor.ground_speed() < 1.5 else 0.0
				if stuck > 0.8:
					stuck = 0.0
					backing = 2.6
					side = -side
			v.set_charge(1.0)
			v._physics_process(1.0 / 60.0)
			t += 1.0 / 60.0
		if left <= 18.0:
			arrived += 1
		gut.p("%s seed %d to %s: %.0f m in %.0f s (%.1f m/s), %.0f m left" % [piece, seed_value, goal, whole, t, (whole - left) / t, left])
	return arrived


## What anyone at the wheel does: look for the gap closest to the goal, clear for a few metres and not too steep.
func _open_heading(v: Vehicle, goal_yaw: float, side: float) -> float:
	for turn: float in [0.0, 0.3, -0.3, 0.6, -0.6, 0.95, -0.95, 1.4, -1.4, 1.9, -1.9]:
		var yaw := goal_yaw + turn * side
		var dir := Vector3(-sin(yaw), 0.0, -cos(yaw))
		var ok := true
		var from := v.motor.position
		for i in 4:
			var next := from + dir * 3.0
			next.y = v.probe.terrain_height(next.x, next.z)
			var rise := next.y - from.y
			if absf(rise) > 3.0 * tan(v.tuning.full_grip_angle()) or v.probe.hull_blocked(Transform3D(Basis(Vector3.UP, yaw), next + Vector3.UP * (v.tuning.clearance + v.tuning.hull_size.y * 0.5))):
				ok = false
				break
			from = next
		if ok:
			return yaw
	return goal_yaw


func test_scout_errands() -> void:
	var arrived := 0
	for s: int in SEEDS:
		arrived += await _errands("scout", s, 90.0)
	assert_gt(arrived, 8, "reaches most places without a road")


func test_crawler_seed_a() -> void:
	await _sim("crawler", SEEDS[0])


func test_crawler_seed_b() -> void:
	await _sim("crawler", SEEDS[1])


func test_crawler_seed_c() -> void:
	await _sim("crawler", SEEDS[2])


func test_crawler_errands() -> void:
	var arrived := 0
	for s: int in SEEDS:
		arrived += await _errands("crawler", s, 200.0)
	assert_gt(arrived, 7, "slow, but it gets there")
