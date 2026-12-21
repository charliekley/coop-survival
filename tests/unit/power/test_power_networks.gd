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


func test_recovery_pod_requires_power_range_and_stops_at_eighty() -> void:
	var host := await _solo()
	var w := host.world
	var key := host.local_player_key()
	var p := w.get_local_player()
	p.set_physics_process(false)
	p.teleport(FAR)
	w.survival.server_damage(key, 30.0, "fall")
	var pod := PowerTestHelper.spawn(w, "recovery_pod", FAR)
	PowerTestHelper.advance(w, 2.0)
	assert_false(pod.powered)
	assert_eq(w.survival.get_stats(key).health, 70.0)
	PowerTestHelper.spawn(w, "solar_panel", FAR + Vector3.RIGHT * 4.0)
	PowerTestHelper.advance(w, 1.0)
	assert_true(pod.powered)
	assert_eq(w.survival.get_stats(key).health, 74.0)
	p.teleport(FAR + Vector3.LEFT * 5.0)
	PowerTestHelper.advance(w, 2.0)
	assert_eq(w.survival.get_stats(key).health, 74.0)
	p.teleport(FAR)
	PowerTestHelper.advance(w, 5.0)
	assert_eq(w.survival.get_stats(key).health, 80.0)


func test_ore_relay_respects_exploration_and_power() -> void:
	var host := await _solo()
	var w := host.world
	var key := host.local_player_key()
	var at := Vector3.INF
	for id in w.gathering.get_node_ids():
		if w.gathering.get_node_def(id).id == "iron_vein":
			at = w.gathering.get_node_position(id)
			break
	assert_true(at.is_finite())
	if not at.is_finite():
		return
	var relay := PowerTestHelper.spawn(w, "ore_relay", at) as FieldStation
	assert_true(relay.deposits(key).is_empty())
	PowerTestHelper.spawn(w, "solar_panel", at + Vector3.RIGHT * 4.0)
	PowerTestHelper.advance(w, 1.0)
	assert_true(relay.powered)
	assert_true(relay.deposits("unexplored").is_empty())
	w.story.survey_position(key, at)
	assert_eq(relay.deposits(key).get("iron_vein"), at)
	w.time_service.set_time(0.0)
	PowerTestHelper.advance(w, 1.0)
	assert_true(relay.deposits(key).is_empty())


func test_recycler_material_balance_and_interlocks() -> void:
	var host := await _solo()
	var w := host.world
	var recycler := PowerTestHelper.spawn(w, "recycler", FAR)
	var feed := w.inventory.get_inventory(recycler.get_input_inventory_id())
	var output := w.inventory.get_inventory(recycler.get_output_inventory_id())
	assert_eq(recycler.link_input_for("scanner"), "")
	feed.add("pickaxe", 1)
	PowerTestHelper.advance(w, 6.0)
	assert_eq(feed.count_of("pickaxe"), 1)
	PowerTestHelper.spawn(w, "solar_panel", FAR + Vector3.RIGHT * 5)
	output.add("stone", 99999)
	PowerTestHelper.advance(w, 6.0)
	assert_eq(feed.count_of("pickaxe"), 1)
	output.clear()
	PowerTestHelper.advance(w, 2.0)
	assert_gt(recycler.progress, 0.0)
	feed.clear()
	feed.add("medkit", 1)
	PowerTestHelper.advance(w, 6.0)
	assert_eq(recycler.progress, 0.0)
	assert_eq(feed.count_of("medkit"), 1)
	feed.clear()
	feed.add("pickaxe", 1)
	PowerTestHelper.advance(w, 5.5)
	assert_true(feed.is_empty())
	assert_eq(output.count_of("scrap_metal"), 1)
	assert_eq(output.count_of("stone"), 1)
	feed.add("scrap_metal", 2)
	PowerTestHelper.advance(w, 6.0)
	assert_eq(output.count_of("iron_ore"), 0)
	feed.add("scrap_metal", 1)
	PowerTestHelper.advance(w, 5.5)
	assert_eq(output.count_of("iron_ore"), 1)
	assert_true(feed.is_empty())


func test_field_studies_require_power_proximity_and_one_sample_per_unlock() -> void:
	var host := await _solo()
	var w := host.world
	var key := w.local_player_key()
	var lab := PowerTestHelper.spawn(w, "research_terminal", FAR)
	var inv := w.inventory.get_player_inventory(key)
	inv.clear()
	PowerTestHelper.advance(w,1.0)
	assert_eq(lab.get_power_demand(),10.0)
	w.inventory.server_give(key,"lumen_cap",2)
	assert_ne(lab.server_configure(key,{"study":"bp_lumen_resin"}),"")
	assert_eq(inv.count_of("lumen_cap"),2)
	PowerTestHelper.spawn(w,"solar_panel",FAR + Vector3.RIGHT*4)
	PowerTestHelper.advance(w,1.0)
	assert_true(lab.powered)
	assert_ne(lab.server_configure(key,{"study":"bp_thrusters"}),"")
	assert_ne(lab.server_configure(key,{"study":"bp_shell_filter"}),"")
	w.get_local_player().teleport(FAR + Vector3.RIGHT*20)
	w.power.request_configure(lab.entity_id,{"study":"bp_lumen_resin"})
	assert_eq(inv.count_of("lumen_cap"),2)
	w.get_local_player().teleport(FAR + Vector3.RIGHT*2)
	for bp: String in ResearchTerminal.SAMPLES:
		var sample: String = ResearchTerminal.SAMPLES[bp]
		if inv.count_of(sample) == 0:
			w.inventory.server_give(key,sample,2)
		w.power.request_configure(lab.entity_id,{"study":bp})
		assert_true(w.unlocks.is_recipe_unlocked(key,bp.trim_prefix("bp_")))
		assert_ne(lab.server_configure(key,{"study":bp}),"")
		assert_eq(inv.count_of(sample),1)


func test_visual_clock_preserves_elapsed_time() -> void:
	assert_eq(Machine.visual_interval(25.0*25.0),0.0)
	assert_eq(Machine.visual_interval(30.0*30.0),1.0/12.0)
	assert_eq(Machine.visual_interval(60.0*60.0),0.25)
	var machine := Machine.new()
	machine._visual_wait = 2.0
	machine._visual_interval = .25
	var frames := 0
	var elapsed := 0.0
	for i in 64:
		var dt := machine.visual_step(1.0/64.0)
		frames += int(dt>0)
		elapsed += dt
	assert_eq(frames,4)
	assert_eq(elapsed,1.0)
	machine.free()


func test_cycle_tracks_work_freezes_and_returns_home() -> void:
	var fx := MachineFx.new()
	fx._machine = Machine.new()
	fx._cycle_part = Node3D.new()
	fx.cycle = MachineFx.Cycle.SMELTER
	fx._machine.powered = true
	fx._machine.progress = 0.67
	fx._work_cycle(1.0)
	var raised := fx._cycle_part.position.y
	assert_gt(raised, 0.3)
	fx._machine.powered = false
	fx._machine.progress = 0.9
	fx._work_cycle(1.0)
	assert_eq(fx._cycle_part.position.y, raised)
	fx._machine.progress = 0.0
	fx._work_cycle(1.0)
	assert_eq(fx._cycle_part.position.y, 0.0)
	fx._machine.free()
	fx._cycle_part.free()
	fx.free()


func test_relay_repair_distance_power_and_retooling() -> void:
	var host := await _solo()
	var w := host.world
	var key := w.local_player_key()
	var bench := PowerTestHelper.spawn(w,"mod_bench",FAR)
	var inv := w.inventory.get_local_inventory()
	inv.clear()
	inv.add("metal_plate",2)
	inv.add("resin",1)
	assert_ne(bench.server_configure(key,{"job":"rebuild"}),"")
	PowerTestHelper.spawn(w,"solar_panel",FAR+Vector3.RIGHT*4)
	PowerTestHelper.advance(w,1.0)
	assert_true(bench.powered)
	assert_eq(bench.get_power_demand(),8.0)
	w.get_local_player().teleport(FAR+Vector3.RIGHT*20)
	w.power.request_configure(bench.entity_id,{"job":"rebuild"})
	assert_eq(inv.count_of("metal_plate"),2)
	w.get_local_player().teleport(FAR+Vector3.RIGHT*2)
	w.power.request_configure(bench.entity_id,{"job":"rebuild"})
	assert_eq(inv.count_of("broken_relay"),1)
	assert_ne(bench.server_configure(key,{"job":"repair"}),"")
	assert_eq(inv.count_of("broken_relay"),1)
	inv.add("copper_wire",1)
	assert_eq(bench.server_configure(key,{"job":"repair"}),"")
	assert_eq(inv.count_of("reserve_mod"),1)
	var base := w.survival.get_max_oxygen(key)
	assert_true(w.inventory.server_equip(key,0))
	assert_eq(w.survival.get_max_oxygen(key),base+25.0)
	assert_true(w.inventory.server_unequip(key,3))
	for job: String in ["lens","drive","lung"]:
		for id: String in ModBench.JOBS[job][1]:
			if id != "reserve_mod":
				inv.add(id,ModBench.JOBS[job][1][id])
		assert_eq(bench.server_configure(key,{"job":job}),"")
		assert_eq(inv.count_of("reserve_mod"),0)
		assert_eq(bench.server_configure(key,{"job":"un"+job}),"")
		assert_eq(inv.to_counts(),{"reserve_mod":1})
	assert_ne(bench.server_configure(key,{"job":"free"}),"")


func test_relay_strip_requires_room_for_both_outputs() -> void:
	var pack := Inventory.new("full",1)
	pack.add("broken_relay",1)
	assert_eq(ModBench.reason(pack,"strip"),"Backpack full")
	assert_eq(pack.to_counts(),{"broken_relay":1})
	pack.resize(2)
	assert_eq(ModBench.reason(pack,"strip"),"")
