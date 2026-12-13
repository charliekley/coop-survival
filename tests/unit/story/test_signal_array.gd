extends NetTest
## The Act 1 finale: the Signal Array charges on power, transmits once and grants the ending log to
## every player (including ones who join later).

const KEY := "local:host"
const CLIENT_KEY := "local:client"
const LATE_KEY := "local:late"
const ENDING_LOG := "log_signal_answer"
const SOLAR_A := Vector3(0, 0, 4)
const SOLAR_B := Vector3(3, 0, 4)


func _array_world(host: Session) -> World:
	var w := host.world
	w.power.auto_tick = false
	w.time_service.paused = true
	w.time_service.set_time(0.5)
	return w


func _charge_time() -> float:
	return float(Content.get_machine("signal_array").params["charge_time"])


func test_alien_alloy_blueprint_unlocks_the_finale() -> void:
	var bp := Content.get_blueprint("bp_alien_alloy")
	assert_true(bp.unlocks_recipes.has("alien_alloy"))
	assert_true(bp.unlocks_build_pieces.has("signal_array"))
	assert_eq(Content.get_build_piece("signal_array").requires_blueprint, "bp_alien_alloy")
	# Keep the list in a local: chaining `.objectives` off the loaded temporary leaks scripts at exit.
	var list := ObjectiveList.load_default()
	var final: ObjectiveDef = list.objectives.back()
	assert_eq(final.target, ENDING_LOG, "the last objective is the finale")
	assert_true(Content.get_log(ENDING_LOG).auto_open)


func test_charges_transmits_and_everyone_gets_the_ending() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var w := _array_world(host)
	var s1 := PowerTestHelper.spawn(w, "solar_panel", SOLAR_A)
	var s2 := PowerTestHelper.spawn(w, "solar_panel", SOLAR_B)
	var arr := PowerTestHelper.spawn(w, "signal_array", Vector3.ZERO) as SignalArrayMachine
	PowerTestHelper.mirror(client.world, "solar_panel", s1.position, s1.entity_id)
	PowerTestHelper.mirror(client.world, "solar_panel", s2.position, s2.entity_id)
	var mirror := PowerTestHelper.mirror(client.world, "signal_array", arr.position, arr.entity_id) as SignalArrayMachine
	PowerTestHelper.advance(w, _charge_time() * 0.5)
	assert_true(arr.powered)
	assert_false(arr.is_transmitted())
	assert_false(w.story.has_log(KEY, ENDING_LOG), "no ending while charging")
	assert_almost_eq(arr.progress, 0.5, 0.02)
	PowerTestHelper.advance(w, _charge_time() * 0.5 + 1.0)
	assert_true(arr.is_transmitted())
	assert_eq(arr.status_text, "Signal sent")
	assert_eq(arr.get_power_demand(), 0.0, "done: frees the power")
	assert_true(w.story.has_log(KEY, ENDING_LOG))
	assert_true(w.story.has_log(CLIENT_KEY, ENDING_LOG))
	var ok := await eventually(func() -> bool: return client.world.story.has_log(CLIENT_KEY, ENDING_LOG), 5.0)
	assert_true(ok, "client received the ending log")
	ok = await eventually(func() -> bool: return mirror.is_transmitted(), 5.0)
	assert_true(ok, "client sees the array as transmitted")
	assert_false(client.world.story.choose_route(StoryService.LIFT))
	assert_true(w.story.choose_route(StoryService.GARDEN))
	assert_true(await eventually(func() -> bool: return client.world.story.route == StoryService.GARDEN, 5.0))


func test_late_joiner_gets_the_ending() -> void:
	var host := await start_host()
	var w := _array_world(host)
	var pos := w.environment.get_spawn_point() + Vector3(6, 0, 6)
	var id := w.building.server_place("signal_array", Transform3D(Basis(), pos), KEY, {"progress": 1.0})
	assert_gt(id, 0)
	PowerTestHelper.advance(w, 2.0)
	assert_true(w.story.has_log(KEY, ENDING_LOG))
	var late := await join_client(host, LATE_KEY)
	PowerTestHelper.advance(w, 2.0)
	assert_true(w.story.has_log(LATE_KEY, ENDING_LOG), "late joiner gets the ending too")
	var ok := await eventually(func() -> bool: return late.world.story.has_log(LATE_KEY, ENDING_LOG), 5.0)
	assert_true(ok, "and it reaches their client")


func test_underpowered_array_does_not_charge_and_progress_saves() -> void:
	var host := await start_host({}, KEY, true)
	var w := _array_world(host)
	PowerTestHelper.spawn(w, "solar_panel", SOLAR_A)
	var arr := PowerTestHelper.spawn(w, "signal_array", Vector3.ZERO) as SignalArrayMachine
	PowerTestHelper.advance(w, _charge_time())
	assert_false(arr.powered, "one panel is not enough")
	assert_eq(arr.progress, 0.0)
	assert_string_starts_with(arr.status_text, "No power")
	var restored := PowerTestHelper.spawn(w, "signal_array", Vector3(8, 0, 0), 0, {"progress": 1.0}) as SignalArrayMachine
	assert_true(restored.is_transmitted(), "transmitted state survives a save")


func test_solo_crossing_all_three_routes_and_save() -> void:
	var solo := await start_host({}, KEY, true)
	var w := _array_world(solo)
	var p := w.get_local_player()
	p.set_physics_process(false)
	assert_eq(w.session.players.size(), 1)
	assert_false(w.story.choose_route(StoryService.LIFT))
	assert_false(w.inventory.get_local_inventory().has_items({"scanner": 1}))
	w.inventory.server_give(KEY, "scrap_metal", 2)
	w.inventory.server_give(KEY, "plant_fiber", 1)
	assert_eq(w.crafting.server_craft(KEY, "scanner", "pod_fabricator"), "")
	assert_true(w.story.has_log(KEY, "log_first_call"))
	PowerTestHelper.spawn(w, "solar_panel", SOLAR_A)
	PowerTestHelper.spawn(w, "solar_panel", SOLAR_B)
	PowerTestHelper.spawn(w, "signal_array", Vector3.ZERO)
	PowerTestHelper.advance(w, _charge_time() + 2.0)
	assert_true(w.story.has_log(KEY, ENDING_LOG))
	assert_false(w.story.choose_route(StoryService.RETURN))
	var fork := w.story.serialize()
	for choice: String in [StoryService.LIFT, StoryService.GARDEN]:
		assert_true(w.story.choose_route(choice))
		assert_true(w.story.has_log(KEY, choice))
		w.story.deserialize(fork)
	for instance: String in ["aft_condenser_0", "aft_condenser_1", "landmark_ruin_ring"]:
		var scan: Dictionary = w.unlocks.scannable_instances[instance]
		var id := str(scan.id)
		p.teleport(scan.pos)
		w.unlocks.request_scan_begin(id, instance)
		if scan.timed:
			await wait_seconds(Content.get_scannable(id).scan_time + 0.1)
		assert_eq(w.unlocks.check_scan(KEY, id, instance), "")
		w.unlocks.request_scan(id, instance)
	assert_eq(w.story.found_count(), 2)
	assert_false(w.story.choose_route(StoryService.RETURN))
	p.teleport(w.story.pickup_positions["log_trail_cave"])
	w.story.request_collect_log("log_trail_cave")
	assert_eq(w.story.found_count(), 3)
	assert_true(w.story.choose_route(StoryService.RETURN))
	w.story.deserialize(JSON.parse_string(JSON.stringify(w.story.serialize())) as Dictionary)
	assert_eq(w.story.route, StoryService.RETURN)
	assert_false(w.story.choose_route(StoryService.LIFT))
