extends NetTest
## Emergent worn trails (GroundWear): very slow, saturating wear from grounded walking on the host;
## clients and late joiners see it; it survives a save.

const CLIENT_KEY := "local:client"
## A straight test route across open meadow near the crash site (world x/z).
const ROUTE_FROM := Vector3(20.0, 0.0, 40.0)
const ROUTE_TO := Vector3(60.0, 0.0, 40.0)
const ROUTE_MID := Vector3(40.0, 0.0, 40.0)
## Wear at which the terrain shader starts to show a trail (terrain.gdshader wear_visible.x).
const FIRST_HINT := 0.03
## Wear of a clear, established path (wear_visible.y).
const CLEAR_PATH := 0.6
const SAMPLE_DT := 0.25
const STEP := 1.25   # m per sample = 5 m/s walking


func _walk(wear: GroundWear, passes: int, sprinting: bool = false) -> void:
	for i in passes:
		wear.server_walk(ROUTE_FROM, ROUTE_TO, sprinting)


func test_wear_is_slow_and_saturates() -> void:
	var host := await start_host({}, "local:host", true)
	var wear := host.world.time_service.wear
	assert_true(wear.is_ready(), "wear map set up")
	_walk(wear, 12)
	assert_lt(wear.get_cell_wear(ROUTE_MID.x, ROUTE_MID.z), FIRST_HINT, "a dozen passes leave no visible trail")
	_walk(wear, 48)
	var faint := wear.get_cell_wear(ROUTE_MID.x, ROUTE_MID.z)
	assert_gt(faint, FIRST_HINT, "~60 passes: a faint trail")
	assert_lt(faint, CLEAR_PATH * 0.5, "...but nowhere near a clear path")
	_walk(wear, 1500)
	var full := wear.get_cell_wear(ROUTE_MID.x, ROUTE_MID.z)
	assert_gt(full, CLEAR_PATH, "long sustained use makes a clear path")
	assert_lte(full, 1.0, "saturates")
	assert_almost_eq(wear.get_cell_wear(ROUTE_MID.x, ROUTE_MID.z + 20.0), 0.0, 0.0001, "only the walked strip wears")


func test_sprinting_wears_more() -> void:
	var host := await start_host({}, "local:host", true)
	var wear := host.world.time_service.wear
	wear.server_walk(Vector3(0, 0, -60), Vector3(40, 0, -60), false)
	wear.server_walk(Vector3(0, 0, -100), Vector3(40, 0, -100), true)
	assert_gt(wear.get_cell_wear(20.0, -100.0), wear.get_cell_wear(20.0, -60.0) * 1.2, "sprint wears faster")


func test_client_walking_wears_and_replicates_to_clients_late_joiners_and_saves() -> void:
	var host := await start_host()
	var client := await join_client(host, CLIENT_KEY)
	var wear := host.world.time_service.wear
	wear.auto_sample = false
	var env := host.world.environment
	var p := host.world.players.get_player_by_key(CLIENT_KEY)
	assert_not_null(p, "client avatar on the host")
	# The client's avatar walks the route over and over (as the host sees it), on the ground.
	for lap in 160:
		var x := ROUTE_FROM.x
		while x <= ROUTE_TO.x:
			p.global_position = Vector3(x, env.get_height(x, ROUTE_FROM.z), ROUTE_FROM.z)
			wear.server_sample(SAMPLE_DT)
			x += STEP
		wear.server_sample(SAMPLE_DT * 100.0)   # walk back unseen: too slow to count
	var host_wear := wear.get_wear(ROUTE_MID.x, ROUTE_MID.z)
	assert_gt(host_wear, FIRST_HINT, "walking wore the ground on the host (%.3f)" % host_wear)
	# Jumping / floating above the ground leaves no wear.
	var before := wear.get_cell_wear(ROUTE_MID.x, ROUTE_MID.z + 30.0)
	for i in 20:
		var x := ROUTE_FROM.x + i * STEP
		p.global_position = Vector3(x, env.get_height(x, ROUTE_FROM.z + 30.0) + 3.0, ROUTE_FROM.z + 30.0)
		wear.server_sample(SAMPLE_DT)
	assert_eq(wear.get_cell_wear(ROUTE_MID.x, ROUTE_MID.z + 30.0), before, "no wear while airborne")
	wear.flush_now()
	var cenv := client.world.environment
	var ok := await eventually(func() -> bool:
		return absf(cenv.get_wear(ROUTE_MID.x, ROUTE_MID.z) - host_wear) < 0.01, 5.0)
	assert_true(ok, "client sees the trail (%.3f)" % cenv.get_wear(ROUTE_MID.x, ROUTE_MID.z))
	var late := await join_client(host, "local:late")
	ok = await eventually(func() -> bool:
		return absf(late.world.environment.get_wear(ROUTE_MID.x, ROUTE_MID.z) - host_wear) < 0.01, 5.0)
	assert_true(ok, "late joiner gets the wear map in the join snapshot")
	# Save round trip.
	var exact := wear.get_cell_wear(ROUTE_MID.x, ROUTE_MID.z)
	var data := host.world.time_service.serialize()
	assert_eq(JSON.parse_string(JSON.stringify(data)).size(), data.size(), "JSON-safe")
	assert_eq(host.world.save_service.save_now(), OK)
	host.shutdown(false)
	await wait_physics_frames(5)
	var host2 := await start_host({"new": false})
	var wear2 := host2.world.time_service.wear
	assert_almost_eq(wear2.get_cell_wear(ROUTE_MID.x, ROUTE_MID.z), exact, 0.0001, "wear restored from the save")
	assert_eq(wear2.active_cell_count(), wear.active_cell_count(), "same worn cells")


func test_old_saves_without_wear_load_clean() -> void:
	var host := await start_host({}, "local:host", true)
	host.world.time_service.deserialize({"time_of_day": 0.4, "day": 2})
	assert_eq(host.world.time_service.wear.active_cell_count(), 0, "no wear in an old save")
