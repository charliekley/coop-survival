extends VehicleTest
## Host and client sharing a vehicle: who drives, what the others see, what the host refuses.

const HOST_KEY := "local:host"
const CLIENT_KEY := "local:client"
var _host: Session
var _client: Session
var _hv: Vehicle
var _cv: Vehicle


func _start() -> void:
	_host = await start_host()
	_client = await join_client(_host)
	for s: Session in [_host, _client]:
		s.world.creatures.ai_enabled = false
	_hv = await place_vehicle(_host, "scout", _host.world.environment.get_poi("crash_site") + Vector3(30, 0, 30))
	var run := open_run(_hv, _hv.global_position, 60.0)
	_host.world.power.vehicles.server_jump(_hv, run.origin, run.basis.get_euler().y)
	var ok := await eventually(func() -> bool: return _client.world.power.vehicles.get_vehicle(_hv.entity_id) != null)
	assert_true(ok, "client has the vehicle")
	_cv = _client.world.power.vehicles.get_vehicle(_hv.entity_id)
	put_player(_host, HOST_KEY, run.origin + run.basis.x * 2.5 + Vector3.UP * 0.5)
	put_player(_host, CLIENT_KEY, run.origin - run.basis.x * 2.5 + Vector3.UP * 0.5)
	await wait_physics_frames(15)


func _client_drives() -> void:
	_client.world.power.vehicles.request_seat(_cv.entity_id)
	assert_true(await eventually(func() -> bool: return _cv.get_driver() == CLIENT_KEY and _hv.get_driver() == CLIENT_KEY), "client drives")
	_cv.autopilot = true


func test_client_drives_and_host_follows() -> void:
	await _start()
	await _client_drives()
	var from := _hv.global_position
	_hv.set_charge(1.0)
	_cv.drive(1.0, 0.0)
	await wait_physics_frames(120)
	assert_gt(from.distance_to(_hv.global_position), 10.0, "the host sees it move")
	assert_lt(_hv.global_position.distance_to(_cv.global_position), 4.0)
	assert_lt(_hv.progress, 1.0, "the host pays the energy")
	var host_copy := _host.world.players.get_player_by_key(CLIENT_KEY)
	assert_true(host_copy.is_riding())
	assert_lt(host_copy.global_position.distance_to(_hv.global_position), 4.0)
	assert_lt(_host.world.building.get_piece_transform(_hv.entity_id).origin.distance_to(_hv.global_position), 0.6)
	assert_eq(_hv.epoch, _cv.epoch)
	assert_eq(_hv.epoch, 1, "an honest drive is never corrected")
	_cv.drive(0, 0, false, true)
	await wait_physics_frames(90)
	_cv.request_leave()
	assert_true(await eventually(func() -> bool: return _hv.get_driver() == "" and _cv.get_driver() == ""), "got out")
	var p := _client.world.players.get_local_player()
	assert_false(p.is_riding())
	assert_lt(p.global_position.distance_to(_cv.global_position), 6.0)
	assert_true(await eventually(func() -> bool: return _hv.parked and _cv.parked and not _hv.is_awake()), "parks")
	await wait_physics_frames(40)
	assert_lt(_hv.global_position.distance_to(_cv.global_position), 0.15, "same resting place")


func test_two_players_one_seat() -> void:
	await _start()
	_client.world.power.vehicles.request_seat(_cv.entity_id)
	_host.world.power.vehicles.request_seat(_hv.entity_id)
	await wait_physics_frames(20)
	assert_eq(_hv.get_driver(), HOST_KEY, "first asked, first served")
	assert_eq(_cv.get_driver(), HOST_KEY)
	assert_false(_client.world.players.get_local_player().is_riding())
	assert_true(_client.world.players.get_player_by_key(HOST_KEY).is_riding())


func test_host_refuses_cheats() -> void:
	await _start()
	await _client_drives()
	var svc := _host.world.power.vehicles
	var id := _hv.entity_id
	var at := _hv.net_pos
	var bad: Array[Vector3] = [Vector3(NAN, 0, 0), Vector3(INF, 0, 0), at + Vector3(200, 0, 0), at + Vector3(0, -30, 0),
		at + Vector3(0, 60, 0), Vector3(319, 40, 0)]
	for p: Vector3 in bad:
		assert_false(svc.server_motion(CLIENT_KEY, id, _hv.epoch, p, 0.0, Vector3.ZERO, Vector3.UP, 0.0, false), "refuses %s" % p)
		assert_eq(problem(_hv), "")
	assert_false(svc.server_motion(CLIENT_KEY, id, _hv.epoch, _hv.net_pos, NAN, Vector3.ZERO, Vector3.UP, 0.0, false))
	assert_false(svc.server_motion(CLIENT_KEY, id, _hv.epoch, _hv.net_pos, 0.0, Vector3(900, 0, 0), Vector3.UP, 0.0, false))
	assert_false(svc.server_motion(HOST_KEY, id, _hv.epoch, _hv.net_pos, 0.0, Vector3.ZERO, Vector3.UP, 0.0, false), "not the driver")
	assert_false(svc.server_motion(CLIENT_KEY, id, _hv.epoch - 1, _hv.net_pos, 0.0, Vector3.ZERO, Vector3.UP, 0.0, false), "stale packet")
	await wait_physics_frames(20)
	assert_eq(_cv.epoch, _hv.epoch, "the driver was sent back")
	assert_lt(_cv.global_position.distance_to(_hv.global_position), 2.0)


func test_a_network_stall_does_not_yank_the_driver_back() -> void:
	await _start()
	await _client_drives()
	var svc := _host.world.power.vehicles
	const STALL_S := 2.5
	svc._clock += STALL_S
	var reached := _hv.net_pos + Vector3(_hv.tuning.top_speed * STALL_S, 0.0, 0.0)
	reached.y = _hv.probe.terrain_height(reached.x, reached.z)
	assert_true(svc.server_motion(CLIENT_KEY, _hv.entity_id, _hv.epoch, reached, _hv.net_yaw, Vector3.ZERO, Vector3.UP, 0.0, false))


func test_driver_disconnects() -> void:
	await _start()
	await _client_drives()
	_cv.drive(1.0, 0.2)
	await wait_physics_frames(80)
	_client.shutdown(false)
	assert_true(await eventually(func() -> bool: return _hv.get_driver() == ""), "seat is free again")
	assert_true(await eventually(func() -> bool: return _hv.parked and not _hv.is_awake(), 12.0), "rolls to a stop")
	assert_eq(problem(_hv), "")
	var pos := Codec.to_v3(_host.world.players.records[CLIENT_KEY]["pos"])
	assert_true(_hv.probe.can_stand(pos), "they come back beside it, not inside")
	assert_lt(pos.distance_to(_hv.global_position), 60.0)


func test_late_join_while_driving() -> void:
	await _start()
	await _client_drives()
	_cv.drive(1.0, 0.0)
	await wait_physics_frames(60)
	var third := await join_client(_host, "local:third")
	assert_true(await eventually(func() -> bool:
		var v := third.world.power.vehicles.get_vehicle(_hv.entity_id)
		return v != null and v.get_driver() == CLIENT_KEY), "late joiner sees who drives")
	var tv := third.world.power.vehicles.get_vehicle(_hv.entity_id)
	await wait_physics_frames(30)
	assert_lt(tv.global_position.distance_to(_hv.global_position), 5.0)
	assert_true(await eventually(func() -> bool:
		var p := third.world.players.get_player_by_key(CLIENT_KEY)
		return p != null and p.is_riding()), "and sees them sitting")


func test_removed_under_a_client() -> void:
	await _start()
	await _client_drives()
	_host.world.building.server_remove(_hv.entity_id, "")
	await wait_physics_frames(30)
	var p := _client.world.players.get_local_player()
	assert_false(p.is_riding())
	assert_true(p.global_position.is_finite())
	assert_eq(_client.world.power.vehicles.get_vehicles().size(), 0)
	assert_false(p.collision.disabled)


## Client drives the Mule, host rides along, a passenger gets up only once it stands.
func test_crawler_with_a_passenger() -> void:
	_host = await start_host()
	_client = await join_client(_host)
	for s: Session in [_host, _client]:
		s.world.creatures.ai_enabled = false
	_hv = await place_vehicle(_host, "crawler", _host.world.environment.get_poi("crash_site") + Vector3(30, 0, 30))
	var run := open_run(_hv, _hv.global_position, 26.0)
	_host.world.power.vehicles.server_jump(_hv, run.origin, run.basis.get_euler().y)
	assert_true(await eventually(func() -> bool: return _client.world.power.vehicles.get_vehicle(_hv.entity_id) != null))
	_cv = _client.world.power.vehicles.get_vehicle(_hv.entity_id)
	put_player(_host, CLIENT_KEY, run.origin + run.basis.x * 3.5 + Vector3.UP * 0.5)
	put_player(_host, HOST_KEY, run.origin - run.basis.x * 3.5 + Vector3.UP * 0.5)
	await wait_physics_frames(15)
	await _client_drives()
	_host.world.power.vehicles.request_seat(_hv.entity_id)
	assert_true(await eventually(func() -> bool: return _cv.seat_of(HOST_KEY) == 1), "both peers see the passenger")
	var from := _hv.global_position
	_cv.drive(1.0, 0.0)
	await wait_physics_frames(150)
	assert_gt(from.distance_to(_hv.global_position), 4.0)
	var rider := _host.world.players.get_local_player()
	assert_true(_host.world.is_sheltered(rider.global_position), "indoors while driving")
	assert_true(_host.world.is_breathable(rider.global_position))
	_host.world.power.vehicles.request_leave()
	await wait_physics_frames(5)
	assert_true(rider.is_riding(), "not while it moves")
	_cv.drive(0, 0, false, true)
	await wait_physics_frames(80)
	_host.world.power.vehicles.request_leave()
	await wait_physics_frames(15)
	assert_false(rider.is_riding())
	assert_true(_hv.is_inside(rider.global_position), "on their feet in the cabin")
	assert_true(await eventually(func() -> bool: return _cv.has_standing()), "the driver's side knows")
	var stop := _cv.global_position
	_cv.drive(1.0, 0.0)
	await wait_physics_frames(60)
	assert_lt(stop.distance_to(_cv.global_position), 0.8, "and holds")
	assert_eq(_hv.epoch, _cv.epoch)
	_client.shutdown(false)
	assert_true(await eventually(func() -> bool: return _hv.parked, 12.0), "parks itself without its driver")
