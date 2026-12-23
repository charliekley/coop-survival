extends DroneTest
## Recon drones with a host and clients: replication, authority, late join, disconnects, two at once.

const GUEST := "local:client"


func _pair() -> Array[Session]:
	var host := await start_host()
	var client := await join_client(host)
	var at := open_spot(host)
	put_player(host, KEY, at)
	put_player(client, GUEST, at + Vector3(3, 0.2, 0))
	await wait_physics_frames(20)
	return [host, client]


func _client_flight(host: Session, client: Session) -> Drone:
	launch(host, GUEST)
	await eventually(func() -> bool: return client.world.power.drones.get_local_drone() != null)
	var d := client.world.power.drones.get_local_drone()
	assert_not_null(d, "client looks through it")
	if d != null:
		d.autopilot = true
	return d


func test_client_launches_flies_and_gets_it_back() -> void:
	var s := await _pair()
	var host := s[0]
	var client := s[1]
	give_drone(host, GUEST)
	await eventually(func() -> bool: return drone_slot(client, GUEST) >= 0)
	client.world.power.drones.request_launch(drone_slot(client, GUEST))
	assert_true(await eventually(func() -> bool: return client.world.power.drones.get_local_drone() != null))
	var mine := client.world.power.drones.get_local_drone()
	mine.autopilot = true
	assert_true(client.world.get_local_player().is_remote())
	assert_false(host.world.get_local_player().is_remote(), "only the pilot's view moves")
	var theirs := host.world.power.drones.get_drone(mine.entity_id)
	var start := theirs.net_pos
	mine.steer(Vector3(0, 0.3, 1))
	assert_true(await eventually(func() -> bool: return theirs.net_pos.distance_to(start) > 8.0, 5.0), "host sees it fly")
	mine.steer(Vector3.ZERO)
	await wait_physics_frames(30)
	assert_lt(theirs.net_pos.distance_to(mine.motor.position), 1.5, "same place on both")
	assert_lt(mine.charge, 1.0, "telemetry arrives")
	client.world.power.drones.request_lamp()
	assert_true(await eventually(func() -> bool: return theirs.lamp and mine.lamp))
	client.world.power.drones.request_release()
	assert_false(client.world.get_local_player().is_remote())
	assert_true(await eventually(func() -> bool: return drone_slot(client, GUEST) >= 0, 15.0), "caught")
	assert_true(await eventually(func() -> bool: return client.world.power.drones.get_drones().is_empty()))
	assert_eq(drones_of(host, [KEY, GUEST]), 1)


func test_host_rejects_cheating_reports() -> void:
	var s := await _pair()
	var host := s[0]
	var d := await _client_flight(host, s[1])
	var svc := host.world.power.drones
	var h := svc.get_drone(d.entity_id)
	var at := h.net_pos
	var still := Vector3.ZERO
	var bad: Array[Array] = [
		[at + Vector3(200, 0, 0), 0.0, still], [at + Vector3(0, 100, 0), 0.0, still], [Vector3(at.x, -50, at.z), 0.0, still],
		[Vector3(NAN, 0, 0), 0.0, still], [at, INF, still], [at, 0.0, Vector3(0, 9999, 0)], [Vector3(99999, at.y, 0), 0.0, still]]
	for b: Array in bad:
		assert_false(svc.server_motion(GUEST, h.entity_id, h.epoch, b[0], b[1], 0.0, b[2], false), str(b))
		assert_lt(h.net_pos.distance_to(at), 3.0)
	assert_false(svc.server_motion(KEY, h.entity_id, h.epoch, at, 0.0, 0.0, still, false), "not the pilot")
	assert_false(svc.server_motion("", h.entity_id, h.epoch, at, 0.0, 0.0, still, false))
	assert_false(svc.server_motion(GUEST, h.entity_id, h.epoch - 1, at, 0.0, 0.0, still, false), "old packet")
	assert_false(svc.server_motion(GUEST, 424242, 0, at, 0.0, 0.0, still, false))
	assert_ne(svc.server_recall(KEY, h.entity_id), "", "not the owner")


func test_two_at_once_and_a_late_joiner_sees_them() -> void:
	var s := await _pair()
	var host := s[0]
	var guest := await _client_flight(host, s[1])
	var own := launch(host, KEY)
	hold_at(own, own.net_pos + Vector3(0, 4, 0))
	assert_not_null(guest)
	host.world.power.drones._add_tag(DroneService.Tag.HAZARD, "vent", Vector3(1, 2, 3), 100.0, 0)
	var third := await join_client(host, "local:late")
	assert_true(await eventually(func() -> bool: return third.world.power.drones.get_drones().size() == 2))
	assert_true(await eventually(func() -> bool: return third.world.power.drones.tags.size() >= 1))
	var seen := third.world.power.drones.get_drone(own.entity_id)
	assert_eq(seen.pilot_key, KEY)
	assert_eq(seen.state, Drone.State.PILOTED)
	assert_true(await eventually(func() -> bool: return seen.global_position.distance_to(own.global_position) < 2.0))
	assert_false(third.world.get_local_player().is_remote())


func test_pilot_disconnects_and_finds_it_again() -> void:
	var s := await _pair()
	var host := s[0]
	var d := await _client_flight(host, s[1])
	var h := host.world.power.drones.get_drone(d.entity_id)
	var home := host.world.players.get_player_by_key(GUEST).global_position
	d.steer(Vector3(0, 0.3, 1))
	await wait_physics_frames(60)
	s[1].shutdown(false)
	assert_true(await eventually(func() -> bool: return host.world.players.get_player_by_key(GUEST) == null, 10.0))
	assert_true(await eventually(func() -> bool: return is_instance_valid(h) and h.state == Drone.State.GROUNDED, 25.0), "it landed")
	assert_eq(problem(h), "")
	assert_lt(h.net_pos.distance_to(home), 8.0, "where they stood")
	assert_eq(h.owner_key, GUEST)
	assert_eq(host.world.power.drones.server_pick_up(KEY, h.entity_id).length() > 0 or drones_of(host, [KEY]) == 1, true)


func test_struck_client_drone_falls_on_every_peer() -> void:
	var s := await _pair()
	var d := await _client_flight(s[0], s[1])
	s[0].world.power.drones.server_struck("drone:%d" % d.entity_id, d.net_pos)
	assert_true(await eventually(func() -> bool: return d.state == Drone.State.GROUNDED, 6.0))
	assert_false(s[1].world.get_local_player().is_remote())
	var h := s[0].world.power.drones.get_drone(d.entity_id)
	await wait_physics_frames(20)
	assert_lt(h.global_position.distance_to(d.global_position), 0.6)
