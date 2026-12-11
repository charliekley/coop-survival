extends NetTest
## Network grouping, satisfaction, solar daylight, biomass fuel, oxygenator (solo world, no network).

## Clear of the escape pod (its built-in locker and workbench are machines too).
const FAR := Vector3(0, 0, -60)


func _solo() -> Session:
	var host := await start_host({}, "local:host", true)
	host.world.power.auto_tick = false
	host.world.time_service.paused = true
	host.world.time_service.set_time(0.5)
	return host


func test_grouping_by_range_and_pole() -> void:
	var host := await _solo()
	var w := host.world
	var a := PowerTestHelper.spawn(w, "solar_panel", FAR + Vector3(0, 0, 0))
	var b := PowerTestHelper.spawn(w, "smelter", FAR + Vector3(6, 0, 0))
	var c := PowerTestHelper.spawn(w, "smelter", FAR + Vector3(30, 0, 0))
	assert_eq(w.power.get_network_stats(a)["machines"], 2, "a+b linked")
	assert_eq(w.power.get_network_stats(c)["machines"], 1, "c isolated")
	var pole := PowerTestHelper.spawn(w, "power_pole", FAR + Vector3(16, 0, 0))
	assert_eq(w.power.get_network_stats(pole)["machines"], 4, "pole (14 m) reaches b and c")
	assert_true(w.power.get_network_machines(a).has(c))


func test_pole_range_joins_far_machine() -> void:
	var host := await _solo()
	var w := host.world
	var a := PowerTestHelper.spawn(w, "solar_panel", FAR + Vector3(0, 0, 0))
	var c := PowerTestHelper.spawn(w, "smelter", FAR + Vector3(13, 0, 0))
	assert_eq(w.power.get_network_stats(a)["machines"], 1, "8 m default range too short")
	var pole := PowerTestHelper.spawn(w, "power_pole", FAR + Vector3(6, 0, 0))
	assert_eq(w.power.get_network_stats(c)["machines"], 3, "pole joins everything")
	pole.on_removed()
	pole.queue_free()
	assert_eq(w.power.get_network_stats(a)["machines"], 1, "network splits again")


func test_satisfaction_and_unsatisfied_load() -> void:
	var host := await _solo()
	var w := host.world
	var solar := PowerTestHelper.spawn(w, "solar_panel", Vector3(0, 0, 0))
	var oxy := PowerTestHelper.spawn(w, "oxygenator", Vector3(3, 0, 0))
	w.power.tick(0.1)
	assert_true(solar.powered)
	assert_true(oxy.powered, "40 W solar covers 10 W oxygenator")
	assert_eq(w.power.get_network_stats(oxy)["consumed"], 10.0)
	# Overload: 3 oxygenators + smelter work... use many oxygenators (10 W each) beyond 40 W.
	for i in 4:
		PowerTestHelper.spawn(w, "oxygenator", Vector3(3, 0, 1 + i))
	w.power.tick(0.1)
	assert_false(oxy.powered, "demand 50 W > 40 W: whole network unpowered")


func test_night_stops_solar() -> void:
	var host := await _solo()
	var w := host.world
	var solar := PowerTestHelper.spawn(w, "solar_panel", Vector3(0, 0, 0))
	var oxy := PowerTestHelper.spawn(w, "oxygenator", Vector3(3, 0, 0))
	w.time_service.set_time(0.0)
	w.power.tick(0.1)
	assert_false(solar.powered)
	assert_false(oxy.powered)
	assert_eq(solar.get_power_output(), 0.0)


func test_biomass_burns_fuel_and_runs_at_night() -> void:
	var host := await _solo()
	var w := host.world
	w.time_service.set_time(0.0)
	var gen := PowerTestHelper.spawn(w, "biomass_generator", Vector3(0, 0, 0))
	var oxy := PowerTestHelper.spawn(w, "oxygenator", Vector3(3, 0, 0))
	w.power.tick(0.1)
	assert_false(oxy.powered, "no fuel")
	w.inventory.get_inventory(gen.get_input_inventory_id()).add("plant_fiber", 2)
	w.power.tick(0.1)
	assert_true(gen.powered)
	assert_true(oxy.powered, "biomass works at night")
	assert_eq(w.inventory.get_inventory(gen.get_input_inventory_id()).count_of("plant_fiber"), 1, "one fiber burning")
	PowerTestHelper.advance(w, 70.0)
	assert_false(oxy.powered, "fuel exhausted after 60 s")


func test_oxygenator_air_provider() -> void:
	var host := await _solo()
	var w := host.world
	var solar := PowerTestHelper.spawn(w, "solar_panel", Vector3(-20, 0, 0))
	var oxy := PowerTestHelper.spawn(w, "oxygenator", Vector3(-17, 0, 0))
	# Keep clear of the escape pod (breathable zone near the crash site).
	var near := Vector3(-15, 0, 0)
	assert_false(w.is_breathable(near), "unpowered before first tick")
	w.power.tick(0.1)
	assert_true(w.is_breathable(near))
	assert_false(w.is_breathable(Vector3(-80, 0, 0)), "outside radius")
	w.time_service.set_time(0.0)
	w.power.tick(0.1)
	assert_false(w.is_breathable(near), "night: unpowered")
	assert_not_null(solar)
	assert_not_null(oxy)


func test_serialize_roundtrip_states() -> void:
	var host := await _solo()
	var w := host.world
	var gen := PowerTestHelper.spawn(w, "biomass_generator", Vector3(0, 0, 0), 0, {"fuel_left": 12.5, "progress": 0.25})
	var st := gen.serialize_entity()
	assert_eq(st["fuel_left"], 12.5)
	assert_eq(st["progress"], 0.25)
	var ex := PowerTestHelper.spawn(w, "auto_extractor", Vector3(20, 0, 0), 0, {"resource_item": "iron_ore"})
	assert_eq((ex as ExtractorMachine).resource_item, "iron_ore")
	assert_true(JSON.stringify(ex.serialize_entity()) != "")
