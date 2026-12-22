extends DroneTest
## One player, one drone: flying, limits, link, hazards, coming home, charging, saving.

var host: Session
var svc: DroneService
var spot: Vector3


func before_each() -> void:
	await super.before_each()
	host = await start_host({}, KEY, true)
	svc = host.world.power.drones
	spot = open_spot(host)
	put_player(host, KEY, spot)
	await wait_physics_frames(5)


func _player() -> Player:
	return host.world.get_local_player()


func test_launch_moves_the_view_and_letting_go_brings_both_back() -> void:
	var d := await _launched()
	var p := _player()
	assert_true(p.is_remote())
	assert_true(p.camera.top_level)
	assert_eq(drone_slot(host, KEY), -1, "it left the pack")
	assert_eq(svc.get_local_drone(), d)
	var body := p.global_position
	d.steer(Vector3(0, 0.2, 1))
	await wait_physics_frames(90)
	assert_gt(d.net_pos.distance_to(spot), 6.0, "it flies")
	assert_lt(p.global_position.distance_to(body), 0.3, "the body stays")
	assert_almost_eq(p.camera.global_position.distance_to(d.global_position), 0.0, 1.0)
	svc.request_release()
	assert_false(p.is_remote(), "back at once")
	assert_false(p.camera.top_level)
	assert_eq(p.camera.transform, Transform3D.IDENTITY)
	assert_true(await eventually(func() -> bool: return drone_slot(host, KEY) >= 0, 15.0), "caught again")
	assert_eq(svc.get_drones().size(), 0)
	assert_eq(drones_of(host, [KEY]), 1)


func _launched(charge: float = 1.0) -> Drone:
	var d := launch(host, KEY, charge)
	await wait_physics_frames(3)
	return d


func test_refusals() -> void:
	assert_ne(svc.server_launch(KEY, 0), "", "empty hand")
	assert_ne(svc.server_launch(KEY, -4), "")
	assert_ne(svc.server_launch(KEY, 9999), "")
	assert_ne(svc.server_launch("nobody", 0), "")
	var slot := give_drone(host, KEY, 0.05)
	assert_string_contains(svc.server_launch(KEY, slot), "flat")
	assert_eq(drones_of(host, [KEY]), 1)
	host.world.inventory.server_take(InventoryService.player_inv_id(KEY), {"recon_drone#5": 1})
	await _launched()
	assert_eq(svc.server_launch(KEY, give_drone(host, KEY)), "One at a time")


func test_never_above_the_ceiling_nor_out_of_the_map() -> void:
	var d := await _launched()
	d.steer(Vector3(0, 1, 0), true)
	for i in 500:
		d.motor.fly(1.0 / 30.0)
	assert_lt(d.motor.altitude(), svc.config.ceiling + 2.0)
	assert_gt(d.motor.altitude(), svc.config.ceiling - 4.0)
	for yaw: float in [0.0, 1.1, 2.4, 3.9, 5.2]:
		d.motor.place(spot + Vector3.UP * 6.0, wrapf(yaw, -PI, PI))
		d.steer(Vector3(0, 0, 1), true)
		for i in 1600:
			d.motor.fly(1.0 / 20.0)
			if i % 40 == 0:
				d._copy_motor()
				var bad := problem(d)
				if bad != "":
					fail_test(bad)
					return
	pass_test("stayed inside")


func test_link_weakens_with_distance_and_loss_brings_it_home() -> void:
	var d := await _launched()
	var near := svc.signal_between(d.probe, spot + Vector3(5, 4, 0), spot)
	var far := svc.signal_between(d.probe, spot + Vector3(80, 20, 0), spot)
	assert_gt(near, 0.85)
	assert_lt(far, near)
	assert_eq(svc.signal_between(d.probe, spot + Vector3(svc.config.signal_range + 5, 20, 0), spot), 0.0)
	svc.config = svc.config.duplicate()
	svc.config.signal_range = 1.0
	assert_true(await eventually(func() -> bool: return not _player().is_remote(), 5.0), "controls dropped")
	assert_true(not is_instance_valid(d) or d.state == Drone.State.RETURNING or d.is_queued_for_deletion())


func test_heat_knocks_it_down_and_it_can_be_called_back() -> void:
	var fields := host.world.environment.get_vent_fields()
	assert_gt(fields.size(), 0)
	var d := await _launched()
	var vent := fields[0]
	put_player(host, KEY, host.world.power.drones.find_rest(vent + Vector3(30, 0, 0)))
	await wait_physics_frames(3)
	vent.y = host.world.get_height(vent.x, vent.z)
	hold_at(d, vent + Vector3.UP * 4.0)
	d.heat = 0.95
	assert_true(await eventually(func() -> bool: return d.state == Drone.State.GROUNDED, 8.0), "down")
	assert_true(d.failed)
	assert_false(_player().is_remote())
	assert_eq(problem(d), "")
	assert_string_contains(svc.server_recall(KEY, d.entity_id), "restarting")
	svc._track[d.entity_id]["down"] = -1000.0
	assert_eq(svc.server_recall(KEY, d.entity_id), "")
	assert_true(await eventually(func() -> bool: return drone_slot(host, KEY) >= 0, 40.0), "home")


func test_flat_battery_lands_and_limps_home() -> void:
	var d := await _launched()
	hold_at(d, spot + Vector3(12, 5, 0))
	d.charge = 0.0001
	assert_true(await eventually(func() -> bool: return d.state == Drone.State.GROUNDED, 8.0))
	assert_eq(problem(d), "")
	svc._track[d.entity_id]["down"] = -1000.0
	assert_eq(svc.server_recall(KEY, d.entity_id), "")
	assert_true(await eventually(func() -> bool: return drone_slot(host, KEY) >= 0, 20.0), "home on its reserve")
	assert_eq(DroneCharge.percent_of(str(host.world.inventory.get_player_inventory(KEY).get_slot(drone_slot(host, KEY))["id"])), 0)


func test_pick_up_by_hand() -> void:
	var d := await _launched(0.8)
	svc.server_knock_down(d, "")
	assert_true(await eventually(func() -> bool: return d.state == Drone.State.GROUNDED, 5.0))
	put_player(host, KEY, d.global_position + Vector3(20, 0, 0))
	assert_eq(svc.server_pick_up(KEY, d.entity_id), "Too far away")
	put_player(host, KEY, d.global_position + Vector3(1, 0, 0))
	assert_eq(svc.server_pick_up(KEY, d.entity_id), "")
	assert_eq(drones_of(host, [KEY]), 1)
	assert_eq(svc.server_pick_up(KEY, d.entity_id if is_instance_valid(d) else 0), "", "twice does nothing")
	assert_eq(drones_of(host, [KEY]), 1)


func test_lost_ones_are_put_back() -> void:
	var d := await _launched()
	svc.server_knock_down(d, "")
	await eventually(func() -> bool: return d.state == Drone.State.GROUNDED, 5.0)
	for bad: Vector3 in [Vector3(spot.x, -300, spot.z), Vector3(9000, 5, 0), Vector3(NAN, 0, 0)]:
		d.net_pos = bad
		svc._watch()
		assert_eq(problem(d), "")
		assert_lt(d.net_pos.distance_to(_player().global_position), 30.0)


func test_death_drops_the_controls() -> void:
	var d := await _launched()
	hold_at(d, spot + Vector3(8, 6, 0))
	host.world.survival.server_damage(KEY, 9999.0, "test")
	await wait_physics_frames(4)
	assert_false(_player().is_remote())
	assert_true(await eventually(func() -> bool: return d.state == Drone.State.GROUNDED, 20.0), "waits by the body")
	assert_lt(d.net_pos.distance_to(spot), 6.0)


func test_low_drones_are_noticed_and_struck() -> void:
	var d := await _launched()
	hold_at(d, spot + Vector3.UP * 3.0)
	assert_eq(svc.creature_snapshots().size(), 1)
	var key := str(svc.creature_snapshots()[0]["key"])
	hold_at(d, spot + Vector3.UP * 15.0)
	assert_eq(svc.creature_snapshots().size(), 0, "safe up high")
	svc.server_struck(key, spot)
	assert_eq(d.state, Drone.State.PILOTED, "out of reach")
	hold_at(d, spot + Vector3.UP * 3.0)
	svc.server_struck(key, spot)
	assert_eq(d.state, Drone.State.FALLING)
	svc.server_struck("drone:junk", spot)
	svc.server_struck("drone:99999", spot)


func test_survey_charts_and_tags_but_scans_nothing() -> void:
	var d := await _launched()
	var w := host.world
	var field := w.environment.get_poi("ore_field")
	field.y = w.get_height(field.x, field.z)
	put_player(host, KEY, field + Vector3(0, 0.2, 40))
	hold_at(d, field + Vector3(0, 14, 34))
	d.motor.yaw = 0.0
	d.pitch = -0.4
	d._copy_motor()
	d.net_pitch = -0.4
	var blueprints := w.unlocks.serialize().duplicate(true)
	assert_true(await eventually(func() -> bool: return not svc.tags.is_empty(), 4.0), "something is tagged")
	assert_true(w.story.explored(KEY, d.net_pos), "charted below it")
	assert_eq(w.unlocks.serialize(), blueprints, "no scan, no unlock")
	var deposits := svc.tags.filter(func(t: Dictionary) -> bool: return int(t["kind"]) == DroneService.Tag.DEPOSIT)
	assert_gt(deposits.size(), 0)
	assert_ne(svc.tag_label(deposits[0]), "")
	assert_lte(svc.tags.size(), svc.config.max_tags)
	assert_lte(svc.nearest_tags(field, 3, 200.0).size(), 3)


func test_power_cell_swap() -> void:
	var slot := give_drone(host, KEY, 0.2)
	assert_string_contains(svc.server_swap_cell(KEY, slot), "power cell")
	host.world.inventory.server_give(KEY, "power_cell", 1)
	assert_eq(svc.server_swap_cell(KEY, slot), "")
	var inv := host.world.inventory.get_player_inventory(KEY)
	assert_eq(str(inv.get_slot(slot)["id"]), "recon_drone")
	assert_eq(inv.count_of("power_cell_empty"), 1)
	assert_eq(inv.count_of("power_cell"), 0)
	assert_string_contains(svc.server_swap_cell(KEY, slot), "full")


func test_charges_beside_a_battery_only() -> void:
	var slot := give_drone(host, KEY, 0.2)
	var inv := host.world.inventory.get_player_inventory(KEY)
	for i in 20:
		svc._charge_carried(KEY, spot, 1.0)
	assert_eq(str(inv.get_slot(slot)["id"]), "recon_drone#20", "nothing from thin air")
	var id := host.world.building.server_place("battery", Transform3D(Basis(), spot + Vector3(2, 0, 0)), KEY)
	var bank := host.world.power.get_machine(id) as BatteryMachine
	assert_not_null(bank)
	bank.progress = 0.9
	await wait_physics_frames(3)
	for i in 20:
		svc._charge_carried(KEY, spot, 1.0)
	assert_gt(DroneCharge.percent_of(str(inv.get_slot(slot)["id"])), 20)
	assert_lt(bank.progress, 0.9, "and the bank paid for it")


func test_save_in_mid_flight_loses_nothing() -> void:
	var d := await _launched(0.7)
	hold_at(d, spot + Vector3(15, 9, 0))
	svc._add_tag(DroneService.Tag.DEPOSIT, "copper_vein", spot, 100.0, 0)
	svc._add_tag(DroneService.Tag.CREATURE, "grazer", spot, 100.0, 5)
	var data: Dictionary = JSON.parse_string(JSON.stringify(host.world.power.serialize()))
	svc._remove(d)
	await wait_physics_frames(3)
	assert_eq(svc.get_drones().size(), 0)
	assert_false(_player().is_remote(), "the view survives losing the drone")
	host.world.power.deserialize(data)
	assert_eq(svc.get_drones().size(), 1)
	var back := svc.get_drones()[0]
	assert_eq(back.state, Drone.State.GROUNDED)
	assert_eq(back.owner_key, KEY)
	assert_almost_eq(back.charge, 0.7, 0.03)
	assert_lt(back.net_pos.distance_to(spot), 8.0, "beside its owner")
	assert_eq(svc.tags.size(), 1, "animals have moved on")


func test_broken_saves_do_no_harm() -> void:
	for junk: Variant in [{}, {"drones": 5}, {"drones": {"drones": [1, null, {}], "tags": [[1], "x", [0, "a", [NAN, 0, 0], 1, 1]]}},
			{"drones": {"drones": [{"owner": 4, "pos": [99999, 0, 0], "charge": 40}], "tags": 3}}]:
		host.world.power.deserialize(junk)
	await wait_physics_frames(3)
	for d: Drone in svc.get_drones():
		assert_eq(problem(d), "")
		assert_lte(d.charge, 1.0)


func test_no_room_in_the_pack_lands_it_beside_the_owner() -> void:
	var d := await _launched()
	var inv := host.world.inventory.get_player_inventory(KEY)
	for i in inv.size():
		if inv.get_slot(i).is_empty():
			inv.set_slot(i, "scanner", 1)
	hold_at(d, spot + Vector3(0, 7, 0))
	svc.server_release(KEY)
	assert_true(await eventually(func() -> bool: return d.state == Drone.State.GROUNDED, 12.0), "not stuck on a helmet")
	assert_lt(d.net_pos.distance_to(spot), 6.0)
	assert_almost_eq(d.net_pos.y, host.world.get_height(d.net_pos.x, d.net_pos.z), 0.5)


func test_wind_only_in_weather() -> void:
	assert_eq(svc.wind_at(spot).length(), 0.0)
	host.world.time_service.server_set_storm(StormCycle.Phase.STORM)
	assert_true(await eventually(func() -> bool: return svc.wind_at(spot).length() > 1.0, 6.0), "a storm pushes")
	assert_gt(svc.weather_loss(spot), 0.05)


func test_no_building_from_up_there() -> void:
	await _launched()
	host.world.building.begin_placement("foundation")
	assert_false(host.world.building.is_placing())
	assert_almost_eq(_player().get_aim_origin().distance_to(_player().global_position), 1.6, 0.5)
