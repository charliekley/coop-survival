extends VehicleTest
## The scout on a solo host: driving, energy, cargo, panel actions, exits, rescue, save.

const KEY := "local:host"
var _host: Session
var _w: World
var _v: Vehicle


func _start() -> void:
	_host = await start_host({}, KEY, true)
	_w = _host.world
	_w.creatures.ai_enabled = false
	_v = await place_vehicle(_host, "scout", _w.environment.get_poi("crash_site") + Vector3(30, 0, 30))
	var run := open_run(_v, _v.global_position, 70.0)
	var at := run.origin
	_w.power.vehicles.server_jump(_v, at, run.basis.get_euler().y)
	put_player(_host, KEY, at + Vector3(2.5, 0.5, 0))
	await wait_physics_frames(50)


func _sit() -> void:
	assert_eq(_w.power.vehicles.server_seat(KEY, _v.entity_id), "", "takes the seat")
	_v.autopilot = true


## Steps the motor by hand, so a test needs no real time.
func _drive(seconds: float, throttle: float, turn: float = 0.0, boost: bool = false, dt: float = 1.0 / 60.0) -> void:
	var t := 0.0
	_v.drive(throttle, turn, boost)
	while t < seconds:
		_v._physics_process(dt)
		var bad := problem(_v)
		if bad != "":
			fail_test(bad)
			return
		t += dt


func test_drives_faster_than_sprinting_and_stops() -> void:
	await _start()
	_sit()
	var from := _v.motor.position
	_drive(3.0, 1.0)
	var p := _w.players.get_local_player()
	assert_gt(_v.get_speed(), p.sprint_speed * 1.2, "outruns a sprint")
	assert_lt(_v.get_speed(), _v.tuning.top_speed + 0.5)
	assert_gt(from.distance_to(_v.motor.position), 15.0)
	_drive(2.0, 1.0, 0.0, true)
	assert_gt(_v.get_speed(), _v.tuning.top_speed * 0.9, "boost")
	_v.drive(0, 0, false, true)
	for i in 180:
		_v._physics_process(1.0 / 60.0)
	assert_lt(_v.get_speed(), 0.5, "the handbrake stops it")
	assert_almost_eq(_v.motor.position.y, _v.probe.terrain_height(_v.motor.position.x, _v.motor.position.z), 1.0)


func test_energy_follows_distance_and_flat_means_limp() -> void:
	await _start()
	_sit()
	_v.set_charge(0.5)
	var before := _v.get_stored()
	var d0 := _v.motor.position
	_drive(3.0, 1.0)
	var used := before - _v.get_stored()
	var ideal := Vector2(d0.x - _v.motor.position.x, d0.z - _v.motor.position.z).length() * _v.tuning.joules_per_metre
	assert_almost_eq(used, ideal, ideal * 0.12)
	_v.set_charge(0.0)
	assert_true(_v.is_limping())
	_drive(3.0, 1.0, 0.0, true)
	assert_between(_v.get_speed(), 0.5, _v.tuning.limp_speed + 0.3, "limps home")
	assert_eq(_v.progress, 0.0)


func test_swaps_a_power_cell_once() -> void:
	await _start()
	var svc := _w.power.vehicles
	_v.set_charge(0.1)
	assert_ne(svc.server_action(KEY, _v.entity_id, "cell"), "", "needs a cell")
	_w.inventory.server_give(KEY, "power_cell", 1)
	assert_eq(svc.server_action(KEY, _v.entity_id, "cell"), "")
	assert_eq(_v.progress, 1.0)
	var inv := _w.inventory.get_player_inventory(KEY)
	assert_eq(inv.count_of("power_cell"), 0)
	assert_eq(inv.count_of("power_cell_empty"), 1)
	_w.inventory.server_give(KEY, "power_cell", 1)
	assert_ne(svc.server_action(KEY, _v.entity_id, "cell"), "", "no swap when full")
	assert_eq(inv.count_of("power_cell"), 1)
	put_player(_host, KEY, _v.global_position + Vector3(20, 2, 0))
	_v.set_charge(0.1)
	assert_eq(svc.server_action(KEY, _v.entity_id, "cell"), "Too far away")


func test_charges_from_a_base_and_never_feeds_it() -> void:
	await _start()
	_v.set_charge(0.2)
	var at := _v.global_position + Vector3(4, 0, 0)
	var bank := PowerTestHelper.spawn(_w, "battery", at) as BatteryMachine
	_w.power.auto_tick = false
	bank.progress = 0.2
	PowerTestHelper.advance(_w, 5.0)
	assert_almost_eq(_v.progress, 0.2, 0.01, "a low bank is left alone")
	bank.progress = 1.0
	PowerTestHelper.advance(_w, 20.0)
	assert_gt(_v.progress, 0.28, "sips from a full bank")
	assert_lt(bank.progress, 1.0)
	assert_eq(_v.max_discharge(0.1), 0.0)
	_sit()
	assert_false(_v.parked)
	assert_eq(_w.power.get_network_machines(_v).size(), 1, "off the network while ridden")


func test_seat_position_view_and_exit() -> void:
	await _start()
	_sit()
	var p := _w.players.get_local_player()
	assert_true(p.is_riding())
	assert_true(p.collision.disabled)
	_drive(1.0, 1.0)
	p._ride(0.016)
	assert_lt(p.global_position.distance_to(_v.seat_transform(0).origin), 0.6, "rides along")
	assert_ne(_w.power.vehicles.server_seat("local:nobody", _v.entity_id), "")
	_w.power.vehicles.server_unseat(KEY)
	assert_false(p.is_riding())
	assert_false(p.collision.disabled)
	assert_true(_v.probe.can_stand(p.global_position), "stands clear")
	assert_between(p.global_position.distance_to(_v.global_position), 0.8, 6.0)


func test_exit_when_every_side_is_blocked() -> void:
	await _start()
	_sit()
	var walls := StaticBody3D.new()
	walls.collision_layer = 1
	for side: Vector3 in [Vector3(1.35, 0, 0), Vector3(-1.35, 0, 0), Vector3(0, 0, 1.9), Vector3(0, 0, -1.9)]:
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(0.3, 6, 5) if side.x != 0.0 else Vector3(3, 6, 0.3)
		cs.shape = b
		cs.position = side + Vector3.UP * 2.0
		walls.add_child(cs)
	_w.add_child(walls)
	walls.global_position = _v.global_position
	await wait_physics_frames(3)
	var out := _w.power.vehicles.find_exit(_v, 0)
	assert_gt(out.y, _v.global_position.y + 1.0, "out over the top")
	assert_true(_v.probe.can_stand(out))


func test_death_empties_the_seat() -> void:
	await _start()
	_sit()
	_w.survival.server_damage(KEY, 1000.0, "test")
	assert_eq(_v.get_driver(), "")
	assert_false(_w.players.get_local_player().is_riding())


func test_removal_with_a_rider_and_cargo() -> void:
	await _start()
	var cargo := _w.inventory.get_inventory(_v.get_cargo_id())
	assert_eq(cargo.size(), 6)
	cargo.add("stone", 5)
	_sit()
	_w.building._try_remove(KEY, _v.entity_id, false)
	assert_not_null(_w.power.vehicles.get_vehicle(_v.entity_id), "cannot be dismantled under someone")
	var had := _w.inventory.get_player_inventory(KEY).count_of("stone")
	_w.building.server_remove(_v.entity_id, KEY)
	await wait_physics_frames(3)
	assert_false(_w.players.get_local_player().is_riding())
	assert_eq(_w.inventory.get_player_inventory(KEY).count_of("stone"), had + 5, "cargo is handed back")


func test_rescue_from_bad_places() -> void:
	await _start()
	var svc := _w.power.vehicles
	for bad: Vector3 in [Vector3(0, -150, 0), Vector3(5000, 0, 0), Vector3(NAN, 0, 0), Vector3(-318, 400, 318)]:
		_v._adopt(Transform3D(Basis(), Vector3.ZERO))
		_v._to = Transform3D(Basis(), bad)
		_v.motor.position = bad
		_v.motor.velocity = Vector3(NAN, 0, 0)
		for i in 90:
			_v._physics_process(1.0 / 60.0)
			svc._physics_process(1.0 / 60.0)
		assert_eq(problem(_v), "", "rescued from %s" % bad)


func test_free_it_and_recall() -> void:
	await _start()
	var svc := _w.power.vehicles
	var home := _v.dock
	var before := _v.global_position
	assert_eq(svc.server_action(KEY, _v.entity_id, "free"), "")
	assert_gt(before.distance_to(_v.motor.position), 1.0, "moved aside")
	assert_ne(svc.server_action(KEY, _v.entity_id, "free"), "", "not twice at once")
	svc.server_jump(_v, clear_spot(_v, _w.environment.get_poi("grove")), 0.0)
	_v.set_charge(1.0)
	_sit_far_refused()
	assert_eq(svc.server_action(KEY, _v.entity_id, "recall"), "", "from any distance")
	assert_lt(_v.motor.position.distance_to(home), 27.0)
	assert_almost_eq(_v.progress, 0.75, 0.01)


func _sit_far_refused() -> void:
	assert_eq(_w.power.vehicles.server_seat(KEY, _v.entity_id), "Too far away")


func test_pod_crater_doorway_is_cleared() -> void:
	await _start()
	var pod := _w.environment.get_pod_transform()
	_w.power.vehicles.server_jump(_v, pod * Vector3(0, 0, 2.2), 0.0)
	for i in 400:
		_v._physics_process(1.0 / 60.0)
	assert_false(_w.building.is_protected_space("scout", _v.motor.get_transform()), "moved out of the hatch")
	assert_eq(problem(_v), "")


func test_bites_hurt_less_and_hunters_give_up() -> void:
	await _start()
	_sit()
	var svc := _w.power.vehicles
	assert_almost_eq(svc.absorb_bite(KEY, 10.0, _v.global_position + Vector3(3, 0, 0)), 3.5, 0.01)
	assert_eq(svc.absorb_bite(KEY, 10.0, _v.global_position), 0.0, "not twice at once")
	assert_lt(_v.hull, 1.0)
	svc._clock += 5.0
	svc.absorb_bite(KEY, 10.0, _v.global_position + Vector3(3, 0, 0))
	assert_true(svc.is_left_alone(KEY))
	svc._clock += 60.0
	assert_false(svc.is_left_alone(KEY))
	assert_eq(svc.absorb_bite("local:other", 10.0, Vector3.ZERO), 10.0, "people on foot as before")
	_drive(2.0, 0.0)
	assert_almost_eq(svc.noise_of(KEY), 1.0, 0.01, "standing still is quiet")
	_drive(2.5, 1.0)
	assert_gt(svc.noise_of(KEY), 1.4)


func test_repair() -> void:
	await _start()
	_v.hull = 0.2
	assert_ne(_w.power.vehicles.server_action(KEY, _v.entity_id, "repair"), "")
	_w.inventory.server_give(KEY, "metal_plate", 2)
	assert_eq(_w.power.vehicles.server_action(KEY, _v.entity_id, "repair"), "")
	assert_eq(_v.hull, 1.0)


func test_save_while_driving() -> void:
	await _start()
	_sit()
	_drive(2.0, 1.0)
	_w.inventory.get_inventory(_v.get_cargo_id()).add("stone", 3)
	_v.hull = 0.6
	var pos := _v.motor.position
	var share := _v.progress
	var built := _w.building.serialize()
	var players := _w.players.serialize()
	var saved := Codec.to_v3(players["records"][KEY]["pos"])
	assert_true(_v.probe.can_stand(saved), "the rider is saved beside it")
	var row: Dictionary = {}
	for e: Dictionary in JSON.parse_string(JSON.stringify(built))["pieces"]:
		if e["piece"] == "scout":
			row = e
	assert_lt(Codec.to_xform(row["xform"]).origin.distance_to(pos), 0.5)
	var id := _w.building.server_place("scout", Codec.to_xform(row["xform"]).translated(Vector3(0, 0, 0)), KEY, row["state"])
	var copy := _w.power.vehicles.get_vehicle(id)
	assert_almost_eq(copy.progress, share, 0.01)
	assert_almost_eq(copy.hull, 0.6, 0.001)
	assert_eq(copy.get_driver(), "")
	assert_lt(copy.dock.distance_to(_v.dock), 0.1)
	# Rows from before a key existed still load.
	copy.deserialize_entity({})
	assert_between(copy.progress, 0.0, 1.0)


func test_walls_and_cliffs() -> void:
	await _start()
	_sit()
	var wall := StaticBody3D.new()
	wall.collision_layer = 4
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(30, 8, 1)
	cs.shape = b
	wall.add_child(cs)
	_w.add_child(wall)
	var dir := _v.motor.forward()
	wall.global_transform = Transform3D(Basis(Vector3.UP, _v.motor.yaw), _v.motor.position + dir * 14.0)
	await wait_physics_frames(2)
	_drive(4.0, 1.0)
	var ahead := (wall.global_position - _v.motor.position).dot(dir)
	assert_gt(ahead, 1.2, "does not pass through a wall at full speed")
	_drive(3.0, 1.0, 0.6, true, 0.12)
	assert_gt((wall.global_position - _v.motor.position).dot(dir), 0.0, "nor on long frames")
