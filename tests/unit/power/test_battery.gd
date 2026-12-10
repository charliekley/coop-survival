extends NetTest
## Battery bank: stores a network's surplus by day and carries its load through the night.

const KEY := "local:host"
const SOLAR_POS := Vector3(0, 0, 3)
const OXY_POS := Vector3(3, 0, 0)


func _world() -> World:
	var host := await start_host({}, KEY, true)
	var w := host.world
	w.power.auto_tick = false
	w.time_service.paused = true
	return w


func test_charges_by_day_and_powers_the_night() -> void:
	var w := await _world()
	w.time_service.set_time(0.5)
	PowerTestHelper.spawn(w, "solar_panel", SOLAR_POS)
	var bat := PowerTestHelper.spawn(w, "battery", Vector3.ZERO) as BatteryMachine
	var oxy := PowerTestHelper.spawn(w, "oxygenator", OXY_POS) as Machine
	PowerTestHelper.advance(w, 10.0)
	assert_true(oxy.powered, "sun runs the oxygenator")
	assert_gt(bat.progress, 0.0, "surplus charges the battery")
	assert_almost_eq(bat.demand_now, 30.0, 0.5, "40 W panel - 10 W oxygenator")
	PowerTestHelper.advance(w, 600.0)
	assert_eq(bat.progress, 1.0, "full")
	w.time_service.set_time(0.0)
	PowerTestHelper.advance(w, 60.0)
	assert_true(oxy.powered, "battery carries the oxygenator at night")
	assert_almost_eq(bat.output_now, 10.0, 0.01)
	assert_almost_eq(bat.get_stored(), bat.get_capacity() - 600.0, 1.0, "10 W for 60 s")
	assert_string_contains(bat.status_text, "supplying")
	var stats := w.power.get_network_stats(oxy)
	assert_true(stats["satisfied"])


func test_runs_flat_then_network_goes_dark() -> void:
	var w := await _world()
	w.time_service.set_time(0.0)
	var bat := PowerTestHelper.spawn(w, "battery", Vector3.ZERO, 0, {"progress": 0.01}) as BatteryMachine
	var oxy := PowerTestHelper.spawn(w, "oxygenator", OXY_POS) as Machine
	PowerTestHelper.advance(w, 1.0)
	assert_true(oxy.powered)
	PowerTestHelper.advance(w, 20.0)
	assert_false(oxy.powered, "120 J lasts 12 s at 10 W")
	assert_almost_eq(bat.progress, 0.0, 0.001)


func test_load_above_max_rate_is_not_covered() -> void:
	var w := await _world()
	w.time_service.set_time(0.0)
	PowerTestHelper.spawn(w, "battery", Vector3.ZERO, 0, {"progress": 1.0})
	var arr := PowerTestHelper.spawn(w, "signal_array", OXY_POS) as Machine
	PowerTestHelper.advance(w, 2.0)
	assert_false(arr.powered, "60 W is more than one battery's 40 W")
	PowerTestHelper.spawn(w, "battery", Vector3(-2.5, 0, 0), 0, {"progress": 1.0})
	PowerTestHelper.advance(w, 2.0)
	assert_true(arr.powered, "two batteries together cover it")
