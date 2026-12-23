extends VehicleTest
## The Mule: walking in, air and shelter, seats that hold while it moves, bunk, fabricator, sun, feeding a camp.

const KEY := "local:host"
var _host: Session
var _w: World
var _v: Crawler
var _p: Player


func _start() -> void:
	_host = await start_host({}, KEY, true)
	_w = _host.world
	_w.creatures.ai_enabled = false
	_w.power.auto_tick = false
	_v = await place_vehicle(_host, "crawler", _w.environment.get_poi("crash_site") + Vector3(30, 0, 30)) as Crawler
	_p = _w.players.get_local_player()
	await _settle()


func _settle() -> void:
	for i in 120:
		_v._physics_process(1.0 / 60.0)
	await wait_physics_frames(3)


func _inside(spot: Vector3 = Vector3(0, 1.05, 1.2)) -> void:
	put_player(_host, KEY, _v.global_transform * spot)
	_v._crowd_wait = 0.0
	_v._physics_process(1.0 / 60.0)


func test_walk_up_the_ramp_and_out() -> void:
	await _start()
	assert_true(_v.parked)
	assert_false(_v._ramp.disabled)
	assert_true(_v._hatch.disabled)
	# Walk with the player's own body from behind the ramp to the seats.
	var from := _v.global_transform * Vector3(0, 0, 6.4)
	from.y = _w.get_height(from.x, from.z) + 0.1
	put_player(_host, KEY, from)
	_p.set_physics_process(false)
	var goal := _v.global_transform * Vector3(0, 1.0, 0.2)
	for i in 240:
		var d := goal - _p.global_position
		d.y = 0.0
		if d.length() < 0.4:
			break
		_p.velocity = d.normalized() * 4.0 + Vector3.UP * (_p.velocity.y - 0.35)
		_p.move_and_slide()
		if _p.is_on_floor():
			_p.velocity.y = 0.0
		await wait_physics_frames(1)
	_p.set_physics_process(true)
	assert_true(_v.is_inside(_p.global_position), "walked in: %s" % _v.to_local(_p.global_position))
	assert_almost_eq(_v.to_local(_p.global_position).y, 1.0, 0.25, "stands on the floor")


func test_cabin_spots_are_free() -> void:
	await _start()
	for spot: Vector3 in Array(_v.seat_spots) + [_v.door_spot, _v.bunk_spot]:
		var at := _v.global_transform * spot
		assert_true(_v.probe.can_stand(at), "room to stand at %s" % spot)
		assert_true(_v.is_inside(at))
	for i in _v.seats.size():
		assert_true(_v.is_inside(_v.seat_transform(i).origin - Vector3.UP * 0.5), "seat %d counts as inside" % i)


func test_air_and_shelter_need_the_cabin_and_charge() -> void:
	await _start()
	var at := _v.global_transform * Vector3(0, 1.1, 1)
	_v.set_charge(0.5)
	assert_true(_w.is_breathable(at))
	assert_true(_w.is_sheltered(at))
	assert_false(_v.provides_air_at(_v.global_transform * Vector3(0, 1.1, 5)))
	_v.set_charge(0.0)
	assert_false(_v.provides_air_at(at), "no charge, no air")
	assert_true(_w.is_sheltered(at), "still a roof")


func test_nobody_stands_while_it_moves() -> void:
	await _start()
	_inside()
	assert_eq(_w.power.vehicles.server_seat(KEY, _v.entity_id, 0), "")
	_v.autopilot = true
	_v.set_charge(1.0)
	_v._crowd = true
	var from := _v.motor.position
	_v._crowd_wait = 100.0
	for i in 90:
		_v.drive(1.0, 0.0)
		_v._physics_process(1.0 / 60.0)
	assert_lt(from.distance_to(_v.motor.position), 0.2, "held by somebody on their feet")
	assert_ne(_v.hold_reason(), "")
	_v._crowd_wait = 0.0
	for i in 120:
		_v.drive(1.0, 0.0)
		_v._physics_process(1.0 / 60.0)
	assert_gt(from.distance_to(_v.motor.position), 2.0, "sets off once everyone sits")
	assert_lt(_v.get_speed(), _v.tuning.top_speed + 0.3)
	assert_false(_v.parked)
	assert_true(_v._ramp.disabled)
	assert_false(_v._hatch.disabled, "hatch shut")
	assert_true(_w.is_sheltered(_v.seat_transform(0).origin))


func test_getting_up_inside_and_stepping_through() -> void:
	await _start()
	_inside()
	var svc := _w.power.vehicles
	svc.server_seat(KEY, _v.entity_id, 2)
	assert_true(_v.parked, "a passenger does not unpark it")
	svc.server_unseat(KEY)
	assert_true(_v.is_inside(_p.global_position), "gets up in the cabin")
	assert_eq(svc.server_action(KEY, _v.entity_id, "step"), "")
	await wait_physics_frames(2)
	assert_false(_v.is_inside(_p.global_position), "out")
	assert_true(_v.probe.can_stand(_p.global_position))
	assert_eq(svc.server_action(KEY, _v.entity_id, "step"), "")
	await wait_physics_frames(2)
	assert_true(_v.is_inside(_p.global_position), "and in")
	assert_eq(svc.server_action(KEY, _v.entity_id, "recall"), "Somebody is in it")
	var at := _v.to_local(_p.global_position)
	assert_eq(svc.server_action(KEY, _v.entity_id, "free"), "")
	await wait_physics_frames(2)
	assert_lt(_v.to_local(_p.global_position).distance_to(at), 0.8, "whoever stands inside comes along")


func test_bunk_and_respawn() -> void:
	await _start()
	_inside(_v.bunk_spot)
	_w.survival.request_set_respawn(_v.entity_id)
	assert_eq(_w.survival.get_respawn_cot(KEY), _v.entity_id)
	assert_true(_v.is_inside(_w.survival.get_respawn_position(KEY)))
	_w.time_service.set_time(0.95)
	_w.time_service.request_sleep(_v.entity_id)
	assert_true(_w.time_service.config.is_cot("crawler"))
	# Coming back while it drives puts you in a seat.
	_v.seats[0] = "local:other"
	_w.power.vehicles._on_player_respawned(KEY)
	assert_gt(_v.seat_of(KEY), 0)


func test_fabricator_uses_its_own_storage() -> void:
	await _start()
	_inside(Vector3(0, 1.05, 0.5))
	var cargo := _w.inventory.get_inventory(_v.get_cargo_id())
	assert_eq(cargo.size(), 24)
	var sources := _w.crafting.get_craft_sources(KEY, _v.entity_id)
	assert_true(sources.has(cargo), "draws on the storage wall")
	assert_eq(_w.crafting._resolve_station(KEY, "circuit_board", _v.entity_id), "fabricator")


func test_sun_life_support_and_feeding() -> void:
	await _start()
	_v.set_charge(0.5)
	_w.time_service.set_time(_w.power.config.solar_peak_time)
	assert_gt(_v.solar_watts(), 15.0)
	PowerTestHelper.advance(_w, 20.0)
	assert_gt(_v.progress, 0.51, "the roof charges it")
	_w.time_service.set_time(0.0)
	_v.set_charge(0.5)
	_inside()
	PowerTestHelper.advance(_w, 20.0)
	assert_lt(_v.progress, 0.5, "breathing costs charge")
	assert_gt(_v.max_discharge(0.1), 0.0, "feeds a camp")
	_v.set_charge(0.2)
	assert_eq(_v.max_discharge(0.1), 0.0, "but keeps a reserve")
	assert_ne(_w.power.vehicles.server_action(KEY, _v.entity_id, "cell"), "", "no cell swap")


func test_charges_a_scout_beside_it() -> void:
	await _start()
	_w.time_service.set_time(0.0)
	_v.set_charge(1.0)
	var spot := _v.global_transform * Vector3(5, 0, 0)
	var scout := await place_vehicle(_host, "scout", spot)
	for i in 120:
		scout._physics_process(1.0 / 60.0)
	scout.set_charge(0.1)
	PowerTestHelper.advance(_w, 20.0)
	assert_gt(scout.progress, 0.2, "the Mule fills the Pika")
	assert_lt(_v.progress, 1.0)


func test_save_round_trip() -> void:
	await _start()
	_v.set_charge(0.42)
	_v.hull = 0.7
	var state: Variant = JSON.parse_string(JSON.stringify(_v.serialize_entity()))
	_v.set_charge(1.0)
	_v.hull = 1.0
	_v.deserialize_entity(state)
	assert_almost_eq(_v.progress, 0.42, 0.01)
	assert_almost_eq(_v.hull, 0.7, 0.001)


func test_wrecks_can_be_reached_on_other_seeds() -> void:
	for s: int in [1234, 77, 4242]:
		var host := await start_host({"seed": s}, KEY, true)
		var v := await place_vehicle(host, "scout", host.world.environment.get_poi("crash_site") + Vector3(30, 0, 30))
		var found := 0
		for entry: Dictionary in ScanProps.LAYOUT:
			if not VehicleWreck.has(str(entry["id"])):
				continue
			found += 1
			var off: Vector2 = entry["off"]
			var at := host.world.environment.get_poi(str(entry["poi"])) + Vector3(off.x, 0, off.y)
			var free := 0
			for i in 12:
				var p := at + Vector3(sin(TAU * i / 12.0), 0, cos(TAU * i / 12.0)) * 4.4
				p.y = host.world.get_height(p.x, p.z) + 0.15
				if v.probe.can_stand(p):
					free += 1
			assert_gt(free, 3, "%s on seed %d has open sides" % [entry["key"], s])
		assert_eq(found, 4)
		host.shutdown(false)


func test_a_player_can_build_it_and_not_dismantle_it_around_someone() -> void:
	var host := await start_host({}, KEY, true)
	var w := host.world
	w.creatures.ai_enabled = false
	for piece: String in ["scout", "crawler"]:
		var probe_car := await place_vehicle(host, "scout", w.environment.get_poi("crash_site") + Vector3(30, 0, 30))
		var run := open_run(probe_car, probe_car.global_position, 14.0)
		w.building.server_remove(probe_car.entity_id, "")
		put_player(host, KEY, run.origin + run.basis.z * 5.5 + Vector3.UP * 0.5)
		await wait_physics_frames(5)
		assert_eq(w.building.check_place(KEY, piece, run), "Blueprint not unlocked")
		w.unlocks.server_unlock(KEY, "bp_" + piece)
		w.inventory.server_give(KEY, w.building.config.build_tool_item, 1)
		var cost: Dictionary = Content.get_build_piece(piece).cost
		assert_eq(w.building.check_place(KEY, piece, run), "Not enough materials")
		for item: String in cost:
			w.inventory.server_give(KEY, item, int(cost[item]))
		var before := w.power.vehicles.get_vehicles().size()
		assert_eq(w.building.check_place(KEY, piece, run), "", "%s fits in open ground" % piece)
		w.building.request_place(piece, run)
		await wait_physics_frames(4)
		assert_eq(w.power.vehicles.get_vehicles().size(), before + 1, "%s built and paid for" % piece)
	var mule: Vehicle
	for v: Vehicle in w.power.vehicles.get_vehicles():
		if v is Crawler:
			mule = v
	put_player(host, KEY, mule.global_transform * Vector3(0, 1.05, 1.2))
	w.building._try_remove(KEY, mule.entity_id, false)
	assert_not_null(w.power.vehicles.get_vehicle(mule.entity_id), "not around somebody standing in it")
