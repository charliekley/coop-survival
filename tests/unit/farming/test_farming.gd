extends NetTest
## Water collector and growbeds: rates, drinking/bottling, planting, growth conditions, fertilizer,
## harvest, save/load, seed drops, and client/late-joiner replication.

const KEY := "local:host"
const FAR := Vector3(0, 0, -60)
const DAY := 0.5
const NIGHT := 0.0
const STEP := 1.0


func _solo() -> Session:
	var host := await start_host({}, KEY, true)
	host.world.power.auto_tick = false
	host.world.time_service.paused = true
	host.world.time_service.set_time(DAY)
	return host


func _player_pos(host: Session, key: String) -> Vector3:
	return host.world.players.get_player_by_key(key).global_position


## Places the machine at the player so interaction is in reach.
func _near(host: Session, piece: String, key: String = KEY) -> Machine:
	return PowerTestHelper.spawn(host.world, piece, _player_pos(host, key) + Vector3(1.5, 0, 0))


func _tick(host: Session, m: Machine, seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		m.machine_tick(STEP)
		t += STEP


func _water_it(bed: GrowbedMachine) -> void:
	bed.water = bed.capacity()


# --- Collector -------------------------------------------------------------------------------------

func test_collector_rate_by_biome_and_time() -> void:
	var host := await _solo()
	var c := PowerTestHelper.spawn(host.world, "water_condenser", FAR) as CollectorMachine
	var cfg := FarmMachine.get_config()
	c.biome_override = "meadow"
	var meadow_day := c.current_rate()
	assert_almost_eq(meadow_day, cfg.collector_base_rate, 0.0001)
	c.biome_override = "grove"
	assert_gt(c.current_rate(), meadow_day, "humid grove is faster")
	c.biome_override = "badlands"
	assert_lt(c.current_rate(), meadow_day, "badlands is slower")
	c.biome_override = "barrens"
	assert_lt(c.current_rate(), meadow_day * 0.5, "barrens slowest")
	c.biome_override = "meadow"
	host.world.time_service.set_time(NIGHT)
	assert_almost_eq(c.current_rate(), meadow_day * cfg.collector_night_mult, 0.0001, "night is faster")
	var filtered := PowerTestHelper.spawn(host.world, "filtered_collector", FAR + Vector3(5, 0, 0)) as CollectorMachine
	filtered.biome_override = "meadow"
	assert_gt(filtered.current_rate(), c.current_rate(), "filtered collector gathers more")


func test_collector_fills_slowly_and_caps() -> void:
	var host := await _solo()
	var c := PowerTestHelper.spawn(host.world, "water_condenser", FAR) as CollectorMachine
	c.biome_override = "meadow"
	assert_eq(c.water_pct, 0)
	_tick(host, c, 600.0)
	assert_gt(c.water, 0.0)
	assert_lt(c.water_pct, 100)
	_tick(host, c, 100000.0)
	assert_eq(c.water_pct, 100, "full")
	assert_almost_eq(c.water, c.capacity(), 0.001)


func test_collector_drink_and_bottle() -> void:
	var host := await _solo()
	var w := host.world
	var c := _near(host, "water_condenser") as CollectorMachine
	c.water = c.capacity()
	w.survival.server_apply_effects(KEY, {"thirst": -90.0})
	var thirst0 := float(w.survival.get_stats(KEY)["thirst"])
	assert_true(c.server_collect(KEY, true))
	assert_gt(float(w.survival.get_stats(KEY)["thirst"]), thirst0, "drinking restores thirst")
	assert_lt(c.water, c.capacity())
	var before := c.water
	var pouches := w.inventory.get_player_inventory(KEY).count_of("water_pouch")
	assert_true(c.server_collect(KEY, false))
	assert_eq(w.inventory.get_player_inventory(KEY).count_of("water_pouch"), pouches + 1)
	assert_lt(c.water, before)
	var far := PowerTestHelper.spawn(w, "water_condenser", FAR) as CollectorMachine
	far.water = far.capacity()
	assert_false(far.server_collect(KEY, true), "out of reach is rejected")
	var empty := _near(host, "water_condenser") as CollectorMachine
	assert_false(empty.server_collect(KEY, true), "nothing to drink from an empty tank")
	var f := _near(host, "filtered_collector") as CollectorMachine
	f.water = f.capacity()
	var filt := w.inventory.get_player_inventory(KEY).count_of("filtered_water")
	assert_true(f.server_collect(KEY, false))
	assert_eq(w.inventory.get_player_inventory(KEY).count_of("filtered_water"), filt + 1, "filtered collector bottles filtered water")


func test_collector_save_roundtrip() -> void:
	var host := await _solo()
	var c := PowerTestHelper.spawn(host.world, "water_condenser", FAR) as CollectorMachine
	c.water = 33.0
	var d := c.serialize_entity()
	var c2 := PowerTestHelper.spawn(host.world, "water_condenser", FAR + Vector3(4, 0, 0), 0, d) as CollectorMachine
	assert_almost_eq(c2.water, 33.0, 0.001)
	assert_eq(c2.water_pct, roundi(33.0 / c.capacity() * 100.0))


# --- Growbed -----------------------------------------------------------------------------------------

func _seed(host: Session, item: String, n: int = 3) -> void:
	host.world.inventory.server_give(KEY, item, n)


func test_plant_requires_seed_and_reach() -> void:
	var host := await _solo()
	var bed := _near(host, "hydro_bed") as GrowbedMachine
	assert_false(bed.server_use(KEY, "bulbstalk_seed"), "no seed in inventory")
	_seed(host, "bulbstalk_seed")
	assert_true(bed.server_use(KEY, "bulbstalk_seed"))
	assert_eq(host.world.inventory.get_player_inventory(KEY).count_of("bulbstalk_seed"), 2, "seed consumed")
	assert_false(bed.server_use(KEY, "bulbstalk_seed"), "small bed has one plot")
	assert_eq(bed.plots_view[0], "bulbstalk_seed|0")
	var far := PowerTestHelper.spawn(host.world, "hydro_bed", FAR) as GrowbedMachine
	assert_false(far.server_use(KEY, "bulbstalk_seed"), "out of reach")


func test_no_growth_without_water_or_light() -> void:
	var host := await _solo()
	var bed := _near(host, "hydro_bed") as GrowbedMachine
	_seed(host, "bulbstalk_seed")
	bed.server_use(KEY, "bulbstalk_seed")
	bed.light_override = true
	_tick(host, bed, 300.0)
	assert_eq(float(bed.plots[0]["growth"]), 0.0, "no water, no growth")
	assert_eq(bed.status_text, "Needs water")
	_water_it(bed)
	bed.light_override = false
	bed._light_timer = 0.0
	_tick(host, bed, 300.0)
	assert_eq(float(bed.plots[0]["growth"]), 0.0, "no light, no growth")
	assert_eq(bed.status_text, "Needs light")
	assert_eq(bed.water, bed.capacity(), "idle plants use no water")
	bed.light_override = true
	bed._light_timer = 0.0
	_tick(host, bed, 300.0)
	assert_gt(float(bed.plots[0]["growth"]), 0.0, "grows with water and light")
	assert_lt(bed.water, bed.capacity(), "growing uses water")


func test_grows_through_stages_then_harvest() -> void:
	var host := await _solo()
	var bed := _near(host, "hydro_bed") as GrowbedMachine
	bed.light_override = true
	_seed(host, "bulbstalk_seed", 1)
	bed.server_use(KEY, "bulbstalk_seed")
	_water_it(bed)
	var cfg := FarmMachine.get_config()
	var crop := cfg.get_crop("bulbstalk_seed")
	var seen: Dictionary = {}
	var t := 0.0
	while t < crop.grow_seconds + 10.0:
		_tick(host, bed, 10.0)
		_water_it(bed)
		seen[bed.plots_view[0]] = true
		t += 10.0
	assert_true(seen.has("bulbstalk_seed|1") and seen.has("bulbstalk_seed|2"), "passes sprout and growing stages")
	assert_eq(bed.plots_view[0], "bulbstalk_seed|%d" % cfg.ripe_stage(), "ripe")
	var inv := host.world.inventory.get_player_inventory(KEY)
	var bulbs := inv.count_of("water_bulb")
	assert_true(bed.server_use(KEY, ""), "harvest")
	assert_eq(inv.count_of("water_bulb"), bulbs + crop.harvest_count)
	assert_eq(inv.count_of("bulbstalk_seed"), crop.seed_return, "seed comes back")
	assert_eq(bed.plots_view[0], "", "plot is free again")


func test_fertilizer_speeds_growth() -> void:
	var host := await _solo()
	var a := _near(host, "hydro_bed") as GrowbedMachine
	var b := _near(host, "hydro_bed") as GrowbedMachine
	for bed: GrowbedMachine in [a, b]:
		bed.light_override = true
		_seed(host, "fiber_sprout", 1)
		bed.server_use(KEY, "fiber_sprout")
		_water_it(bed)
	var cfg := FarmMachine.get_config()
	host.world.inventory.server_give(KEY, cfg.fertilizer_item, 1)
	assert_true(b.server_use(KEY, cfg.fertilizer_item), "fertilize")
	assert_true(b.fed)
	assert_false(a.server_use(KEY, cfg.fertilizer_item), "none left")
	_tick(host, a, 100.0)
	_tick(host, b, 100.0)
	assert_almost_eq(float(b.plots[0]["growth"]), float(a.plots[0]["growth"]) * cfg.fertilizer_mult, 0.0001)


func test_water_item_and_large_bed() -> void:
	var host := await _solo()
	var bed := _near(host, "growbed_large") as GrowbedMachine
	assert_eq(bed.plot_count(), 4)
	host.world.inventory.server_give(KEY, "water_pouch", 2)
	assert_true(bed.server_use(KEY, "water_pouch"))
	assert_almost_eq(bed.water, FarmMachine.get_config().bed_water_items["water_pouch"], 0.001)
	assert_gt(bed.water_pct, 0)
	_seed(host, "fiber_sprout", 4)
	for i in 4:
		assert_true(bed.server_use(KEY, "fiber_sprout"))
	assert_false(bed.server_use(KEY, "fiber_sprout"), "full")
	assert_eq(bed.plots_view.size(), 4)
	bed.light_override = true
	_tick(host, bed, 60.0)
	for p: Dictionary in bed.plots:
		assert_gt(float(p["growth"]), 0.0)
	var one := bed.water
	_tick(host, bed, 10.0)
	var four_use := one - bed.water
	var small := _near(host, "hydro_bed") as GrowbedMachine
	small.light_override = true
	_seed(host, "fiber_sprout", 1)
	small.server_use(KEY, "fiber_sprout")
	small.water = 30.0
	_tick(host, small, 10.0)
	assert_almost_eq(four_use, (30.0 - small.water) * 4.0, 0.001, "water use scales with plants")


func test_sky_roof_blocks_sun_and_grow_light_lights() -> void:
	var host := await _solo()
	var w := host.world
	var bed := PowerTestHelper.spawn(w, "hydro_bed", FAR) as GrowbedMachine
	await wait_physics_frames(2)
	assert_true(bed.sun_reaches(), "open sky at noon")
	var roof := StaticBody3D.new()
	roof.collision_layer = Machine.LAYER_STRUCTURE
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(6, 0.2, 6)
	cs.shape = shape
	roof.add_child(cs)
	w.entities.add_child(roof)
	roof.global_position = FAR + Vector3(0, 3, 0)
	await wait_physics_frames(2)
	assert_false(bed.sun_reaches(), "a roof blocks the sun")
	var lamp := PowerTestHelper.spawn(w, "grow_light", FAR + Vector3(1.5, 0, 0)) as GrowLightMachine
	assert_false(bed._measure_light(), "unpowered lamp does nothing")
	lamp.powered = true
	assert_true(bed._measure_light(), "powered lamp lights the bed")
	w.time_service.set_time(NIGHT)
	var open := PowerTestHelper.spawn(w, "hydro_bed", FAR + Vector3(30, 0, 0)) as GrowbedMachine
	await wait_physics_frames(2)
	assert_false(open.sun_reaches(), "no sun at night")


func test_growbed_save_roundtrip() -> void:
	var host := await _solo()
	var bed := _near(host, "growbed_large") as GrowbedMachine
	bed.light_override = true
	_seed(host, "lumen_spore", 2)
	bed.server_use(KEY, "lumen_spore")
	bed.server_use(KEY, "lumen_spore")
	_water_it(bed)
	bed.fert_left = 123.0
	_tick(host, bed, 200.0)
	var d := bed.serialize_entity()
	var json := JSON.stringify(d)
	var back := JSON.parse_string(json) as Dictionary
	var bed2 := PowerTestHelper.spawn(host.world, "growbed_large", FAR, 0, back) as GrowbedMachine
	assert_eq(bed2.plots.size(), 4)
	assert_almost_eq(float(bed2.plots[0]["growth"]), float(bed.plots[0]["growth"]), 0.0001)
	assert_almost_eq(bed2.water, bed.water, 0.001)
	assert_almost_eq(bed2.fert_left, bed.fert_left, 0.001)
	assert_eq(bed2.plots_view, bed.plots_view)


func test_wild_plants_can_drop_seeds() -> void:
	var host := await _solo()
	var g := host.world.gathering
	g.config.min_hit_interval_s = 0.0
	for pair: Array in [["water_bulb_plant", "bulbstalk_seed"], ["fiber_plant", "fiber_sprout"]]:
		var def := Content.get_resource_node(str(pair[0]))
		assert_true(def.bonus_drops.has(pair[1]), "%s can drop a seed" % pair[0])
		var node_id := -1
		for id: int in g.get_node_ids():
			if g.get_node_def(id).id == pair[0] and g.is_node_alive(id):
				node_id = id
				break
		assert_ne(node_id, -1)
		var saved := def.bonus_drops
		def.bonus_drops = {pair[1]: 1.0}
		var inv := host.world.inventory.get_player_inventory(KEY)
		var before := inv.count_of(str(pair[1]))
		while g.is_node_alive(node_id):
			g.server_hit(KEY, node_id, "")
		def.bonus_drops = saved
		assert_eq(inv.count_of(str(pair[1])), before + 1)


# --- Multiplayer ---------------------------------------------------------------------------------------

func test_client_plants_host_grows_client_sees_and_harvests() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var w := host.world
	w.power.auto_tick = false
	w.time_service.paused = true
	w.time_service.set_time(DAY)
	var ckey := client_key(client)
	var bed := _near(host, "hydro_bed", ckey) as GrowbedMachine
	bed.light_override = true
	var mirror := PowerTestHelper.mirror(client.world, "hydro_bed", bed.position, bed.entity_id) as GrowbedMachine
	var cinv := w.inventory.get_player_inventory(ckey)
	w.inventory.server_give(ckey, "fiber_sprout", 1)
	w.inventory.server_give(ckey, "water_pouch", 1)
	mirror.request_use("fiber_sprout")
	assert_true(await eventually(func() -> bool: return mirror.plots_view.size() > 0 and mirror.plots_view[0] == "fiber_sprout|0"), "client sees the planted seed")
	assert_eq(cinv.count_of("fiber_sprout"), 0)
	mirror.request_use("water_pouch")
	assert_true(await eventually(func() -> bool: return mirror.water_pct > 0), "client sees water")
	var crop := FarmMachine.get_config().get_crop("fiber_sprout")
	PowerTestHelper.advance(w, crop.grow_seconds * 0.5, 5.0)
	assert_true(await eventually(func() -> bool: return mirror.plots_view[0] == "fiber_sprout|1"), "client sees a growth stage")
	assert_true(mirror.lit)
	_water_it(bed)
	PowerTestHelper.advance(w, crop.grow_seconds, 5.0)
	var ripe := "fiber_sprout|%d" % FarmMachine.get_config().ripe_stage()
	assert_true(await eventually(func() -> bool: return mirror.plots_view[0] == ripe), "client sees ripe")
	var fiber := cinv.count_of("plant_fiber")
	mirror.request_use("")
	assert_true(await eventually(func() -> bool: return cinv.count_of("plant_fiber") == fiber + crop.harvest_count), "client harvested")
	assert_true(await eventually(func() -> bool: return mirror.plots_view[0] == ""), "plot freed on the client")
	client.world.power.auto_tick = false


func test_late_joiner_sees_growbed_and_collector() -> void:
	var host := await start_host()
	var w := host.world
	w.power.auto_tick = false
	var pos := w.environment.get_spawn_point() + Vector3(6, 0, 6)
	var bed_id := w.building.server_place("hydro_bed", Transform3D(Basis(), pos), KEY, {
		"water": 30.0, "plots": [{"seed": "bulbstalk_seed", "growth": 0.7}]})
	var col_id := w.building.server_place("water_condenser", Transform3D(Basis(), pos + Vector3(4, 0, 0)), KEY, {"water": 60.0})
	assert_gt(bed_id, 0)
	var late := await join_client(host)
	var ok := await eventually(func() -> bool:
		var b := late.world.building.get_piece_node(bed_id) as GrowbedMachine
		var c := late.world.building.get_piece_node(col_id) as CollectorMachine
		return b != null and c != null and b.plots_view.size() > 0 and b.plots_view[0] == "bulbstalk_seed|2" \
			and b.water_pct == 50 and c.water_pct == 50, 6.0)
	assert_true(ok, "late joiner sees the stage, the bed water and the collector level")


func test_farm_machines_stay_off_the_power_grid() -> void:
	var host := await _solo()
	var w := host.world
	var lamp := PowerTestHelper.spawn(w, "grow_light", FAR) as GrowLightMachine
	var bed := PowerTestHelper.spawn(w, "hydro_bed", FAR + Vector3(2, 0, 0))
	var col := PowerTestHelper.spawn(w, "water_condenser", FAR + Vector3(4, 0, 0))
	assert_eq(w.power.get_network_stats(lamp)["machines"], 1, "lamp is alone")
	assert_eq(w.power.get_network_stats(bed)["machines"], 1)
	assert_eq(w.power.get_network_stats(col)["machines"], 1)


func test_skylight_admits_sun_until_an_opaque_roof_blocks_it() -> void:
	var host := await _solo()
	var w := host.world
	var bed := PowerTestHelper.spawn(w, "hydro_bed", FAR) as GrowbedMachine
	for height: float in [3.0, 6.0]:
		w.building.server_place("skylight", Transform3D(Basis.IDENTITY, FAR + Vector3.UP * height), KEY)
	await wait_physics_frames(3)
	assert_true(bed.sun_reaches())
	w.time_service.set_time(NIGHT)
	assert_false(bed.sun_reaches())
	w.time_service.set_time(DAY)
	w.building.server_place("roof", Transform3D(Basis.IDENTITY, FAR + Vector3.UP * 9.0), KEY)
	await wait_physics_frames(3)
	assert_false(bed.sun_reaches())


func test_every_crop_has_a_model_per_stage() -> void:
	var cfg := load(FarmConfig.CONFIG_PATH) as FarmConfig
	var max_tris := 650
	for crop: CropDef in cfg.crops:
		assert_not_null(Content.get_resource_node(crop.visual_node), "%s borrows a wild plant's material" % crop.seed_item)
		var last := 0.0
		for stage in cfg.ripe_stage() + 1:
			var mesh := GrowbedMachine.crop_mesh(crop, stage)
			assert_not_null(mesh, "%s stage %d" % [crop.seed_item, stage])
			if mesh == null:
				continue
			var top := mesh.get_aabb().end.y
			assert_gt(top, last, "%s grows taller at stage %d" % [crop.seed_item, stage])
			last = top
			assert_lt((mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3, max_tris, "%s stage %d triangles" % [crop.seed_item, stage])
