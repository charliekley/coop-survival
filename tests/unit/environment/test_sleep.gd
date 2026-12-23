extends NetTest
## Sleeping cots: the night is skipped only when every living player sleeps in a cot at night.

const CLIENT_KEY: String = "local:client"


func _cot_near(host: Session, pos: Vector3) -> int:
	var p := Vector3(pos.x + 1.5, host.world.get_height(pos.x + 1.5, pos.z), pos.z)
	return host.world.building.server_place("sleeping_cot", Transform3D(Basis.IDENTITY, p), "local:host")


func test_night_skips_only_when_everyone_sleeps() -> void:
	var host := await start_host()
	var client := await join_client(host, CLIENT_KEY)
	host.world.time_service.paused = true
	host.world.time_service.set_time(0.9)
	var host_p := host.world.get_local_player()
	var host_cot := _cot_near(host, host_p.global_position)
	var client_p := host.world.players.get_player_by_key(CLIENT_KEY)
	var client_cot := _cot_near(host, client_p.global_position)
	assert_ne(host_cot, 0)
	assert_ne(client_cot, 0)
	await wait_physics_frames(3)
	var day_before := host.world.time_service.day
	host.world.time_service.request_sleep(host_cot)
	await wait_physics_frames(3)
	assert_true(host.world.time_service.is_night(), "one sleeper is not enough")
	assert_true(await eventually(func() -> bool: return client.world.time_service.sleeping_count == 1, 5.0),
		"client sees 1 asleep")
	assert_eq(client.world.time_service.sleep_needed, 2)
	client.world.time_service.request_sleep(client_cot)
	assert_true(await eventually(func() -> bool: return not host.world.time_service.is_night(), 5.0), "night skipped")
	assert_almost_eq(host.world.time_service.get_time_of_day(), host.world.time_service.config.wake_time, 0.01)
	assert_eq(host.world.time_service.day, day_before + 1, "a new day")
	assert_true(await eventually(func() -> bool: return not client.world.time_service.is_night(), 5.0), "client woke up too")


func test_sleep_rejected_in_daytime_or_far_from_cot() -> void:
	var host := await start_host()
	var client := await join_client(host, CLIENT_KEY)
	host.world.time_service.paused = true
	host.world.time_service.set_time(0.5)
	var client_p := host.world.players.get_player_by_key(CLIENT_KEY)
	var cot := _cot_near(host, client_p.global_position)
	client.world.time_service.request_sleep(cot)
	await wait_physics_frames(10)
	assert_true(host.world.time_service.sleepers.is_empty(), "no sleeping in daytime")
	host.world.time_service.set_time(0.9)
	var far_cot := _cot_near(host, client_p.global_position + Vector3(30, 0, 0))
	client.world.time_service.request_sleep(far_cot)
	await wait_physics_frames(10)
	assert_true(host.world.time_service.sleepers.is_empty(), "must be next to the cot")
