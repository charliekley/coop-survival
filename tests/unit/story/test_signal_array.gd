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
