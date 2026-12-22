extends VehicleTest
## Both vehicles at full throttle into the edge of the map, on the new mountain foot (terrain 5) and on an old
## world (terrain 4). The invisible EdgeGuard walls must stop them even without the vehicles' own limit.

const KEY := "local:host"
const YAWS: Array[float] = [0.0, PI * 0.5, PI, -PI * 0.5]


## An old world the way players have one: a save made on that terrain.
func _reopen_as(host: Session, version: int) -> Session:
	var saves := host.world.save_service
	assert_eq(saves.save_now(), OK)
	var data := saves.read_save()
	data["world"]["info"]["terrain_version"] = version
	var path := saves.save_path()
	host.shutdown(false)
	assert_eq(SaveIO.write_atomic(path, JSON.stringify(data), 0, true), OK)
	return await start_host({"new": false}, KEY, true)


func _edges(piece: String, version: int) -> void:
	var host := await start_host({}, KEY, true)
	if version != GameEnvironment.TERRAIN_VERSION:
		host = await _reopen_as(host, version)
	var w := host.world
	w.creatures.ai_enabled = false
	assert_eq(w.environment.terrain_version, version, "the world asked for")
	var guard := w.environment.find_child("EdgeGuard", true, false) as CollisionObject3D
	assert_not_null(guard, "every world has the walls")
	assert_ne(guard.collision_layer & VehicleProbe.MASK_HULL, 0, "vehicle sweeps see them")
	var v := await place_vehicle(host, piece, w.environment.get_poi("crash_site") + Vector3(25, 0, 25))
	var half := v.probe.half_map
	for yaw: float in YAWS:
		var dir := Vector3(-sin(yaw), 0, -cos(yaw))
		var high := dir * (half - 2.0) + Vector3.UP * 150.0
		assert_true(v.probe.hull_blocked(Transform3D(Basis(Vector3.UP, yaw), high)), "a wall high up at %s" % dir)
		assert_false(w.power.vehicles.find_spot(v, dir * (half + 40.0), 0.0).origin.is_finite(), "nothing is set down outside")
	for own_limit: bool in [true, false]:
		v.motor.map_margin = w.power.vehicles.config.map_margin if own_limit else 0.0
		for yaw: float in YAWS:
			var dir := Vector3(-sin(yaw), 0, -cos(yaw))
			var side := Vector3(dir.z, 0, -dir.x)
			var start := Vector3.INF
			for shift: float in [0.0, 40.0, -40.0, 80.0, -80.0, 120.0, -120.0]:
				var spot := w.power.vehicles.find_spot(v, dir * (half - 58.0) + side * shift, 0.0)
				if spot.origin.is_finite():
					start = spot.origin
					break
			assert_true(start.is_finite(), "level ground near the edge")
			v._adopt(Transform3D(Basis(Vector3.UP, yaw), start))
			for i in 700:
				v.motor.throttle = 1.0
				v.motor.boost = true
				v.motor.turn = sin(i * 0.03) * 0.3
				v.motor.step(1.0 / 30.0 if i % 7 else 0.2)
				var p := v.motor.position
				if absf(p.x) > half - 2.0 or absf(p.z) > half - 2.0 or not p.is_finite() \
						or p.y < v.probe.terrain_height(p.x, p.z) - GROUND_TOLERANCE:
					fail_test("%s on terrain %d left at %s (own limit %s)" % [piece, version, p, own_limit])
					return
	pass_test("stayed on the map")


func test_scout_terrain_5() -> void:
	await _edges("scout", 5)


func test_scout_terrain_4() -> void:
	await _edges("scout", 4)


func test_crawler_terrain_5() -> void:
	await _edges("crawler", 5)


func test_crawler_terrain_4() -> void:
	await _edges("crawler", 4)
