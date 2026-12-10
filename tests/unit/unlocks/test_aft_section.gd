extends NetTest
## The aft section wreck: far-off POI, its scannables and log, life-support machines, mining drill.

const KEY := "local:host"
const CLIENT_KEY := "local:client"
const MIN_TREK := 150.0
const FLAT_PROBE := 8.0
const FLAT_TOLERANCE := 0.6
const CONDENSER_SECONDS := 60.0
const SOLAR_OFFSET := Vector3(0, 0, 4)


func test_poi_is_a_long_flat_trek_away() -> void:
	var host := await start_host({}, KEY, true)
	var env := host.world.environment
	var aft := env.get_poi("aft_section")
	assert_gt(Vector2(aft.x, aft.z).length(), MIN_TREK, "aft section is far from the crash")
	for d: Vector3 in [Vector3(FLAT_PROBE, 0, 0), Vector3(0, 0, FLAT_PROBE), Vector3(-FLAT_PROBE, 0, 0)]:
		assert_almost_eq(env.get_height(aft.x + d.x, aft.z + d.z), aft.y, FLAT_TOLERANCE, "flat pad")
	assert_not_null(host.world.find_child("AftWreckBody", true, false), "wreck collision built")


func test_aft_section_has_an_air_pocket() -> void:
	var host := await start_host({}, KEY, true)
	var env := host.world.environment
	var aft := env.get_poi("aft_section")
	assert_true(host.world.is_breathable(aft + env.config.aft_air_offset), "air in front of the hull")
	assert_false(host.world.is_breathable(aft + Vector3(0, 0, 30)), "no air 30 m out")


func test_condensers_unlock_life_support_and_grant_log() -> void:
	var host := await start_host({}, KEY, true)
	var u := host.world.unlocks
	var aft := host.world.environment.get_poi("aft_section")
	for k: String in ["aft_condenser_0", "aft_condenser_1", "aft_drill_0", "aft_thruster_0"]:
		var pos: Vector3 = u.scannable_instances[k]["pos"]
		assert_lt(Vector2(pos.x - aft.x, pos.z - aft.z).length(), 15.0, "%s at the aft section" % k)
	assert_eq(u.server_register_scan(KEY, "aft_condenser", "aft_condenser_0").size(), 0)
	assert_eq(u.server_register_scan(KEY, "aft_condenser", "aft_condenser_1"), PackedStringArray(["bp_life_support"]))
	assert_true(u.is_build_piece_unlocked(KEY, "water_condenser"))
	assert_true(u.is_build_piece_unlocked(KEY, "hydro_bed"))
	assert_true(host.world.story.has_log(KEY, "log_aft_hydroponics"))
	assert_eq(u.server_register_scan(KEY, "survey_drill", "aft_drill_0"), PackedStringArray(["bp_mining_drill"]))
	assert_true(u.is_recipe_unlocked(KEY, "mining_drill"))
	assert_eq(u.server_register_scan(KEY, "aft_thruster", "aft_thruster_0"), PackedStringArray(["bp_thrusters"]))
	assert_true(u.is_recipe_unlocked(KEY, "thruster_pack"))


func test_pilot_log_pickup_is_at_the_aft_section() -> void:
	var host := await start_host({}, KEY, true)
	var aft := host.world.environment.get_poi("aft_section")
	var pos: Vector3 = host.world.story.pickup_positions["log_aft_pilot"]
	assert_lt(Vector2(pos.x - aft.x, pos.z - aft.z).length(), 15.0)


func test_condenser_and_hydro_bed_produce_while_powered() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var w := host.world
	w.power.auto_tick = false
	w.time_service.paused = true
	w.time_service.set_time(0.5)
	var solar := PowerTestHelper.spawn(w, "solar_panel", SOLAR_OFFSET)
	var condenser := PowerTestHelper.spawn(w, "water_condenser", Vector3.ZERO) as Machine
	var bed := PowerTestHelper.spawn(w, "hydro_bed", Vector3(2.5, 0, 0)) as Machine
	PowerTestHelper.mirror(client.world, "solar_panel", solar.position, solar.entity_id)
	var mirror := PowerTestHelper.mirror(client.world, "water_condenser", condenser.position, condenser.entity_id)
	PowerTestHelper.mirror(client.world, "hydro_bed", bed.position, bed.entity_id)
	PowerTestHelper.advance(w, CONDENSER_SECONDS)
	var water := w.inventory.get_inventory(condenser.get_output_inventory_id())
	var paste := w.inventory.get_inventory(bed.get_output_inventory_id())
	assert_gt(water.count_of("filtered_water"), 0, "condenser made water")
	assert_gt(paste.count_of("bio_paste"), 0, "hydro bed grew paste")
	var ok := await eventually(func() -> bool: return mirror.resource_item == "filtered_water", 5.0)
	assert_true(ok, "client mirror knows what the condenser makes")


func test_condenser_idle_at_night() -> void:
	var host := await start_host({}, KEY, true)
	var w := host.world
	w.power.auto_tick = false
	w.time_service.paused = true
	w.time_service.set_time(0.0)
	PowerTestHelper.spawn(w, "solar_panel", SOLAR_OFFSET)
	var condenser := PowerTestHelper.spawn(w, "water_condenser", Vector3.ZERO) as Machine
	PowerTestHelper.advance(w, CONDENSER_SECONDS)
	assert_eq(w.inventory.get_inventory(condenser.get_output_inventory_id()).count_of("filtered_water"), 0)
	assert_eq(condenser.status_text, "No power")


func test_mining_drill_mines_twice_as_fast() -> void:
	var host := await start_host({}, KEY, true)
	var g := host.world.gathering
	g.config.min_hit_interval_s = 0.0
	host.world.inventory.get_player_inventory(KEY).add("mining_drill", 1)
	var rock := 0
	for id in g.get_node_ids():
		if g.get_node_def(id).id == "rock":
			rock = id
			break
	var hits := g.get_node_def(rock).hits_to_break
	host.world.players.get_player_by_key(KEY).global_position = g.get_node_position(rock) + Vector3(1.5, 0.5, 0)
	for i in ceili(hits / 2.0):
		g.request_hit(rock, "mining_drill")
		await wait_physics_frames(2)
	assert_false(g.is_node_alive(rock), "%d-hit rock broken in %d drill hits" % [hits, ceili(hits / 2.0)])


func test_field_cooker_makes_stew_and_it_keeps_you_fed() -> void:
	var host := await start_host({}, KEY, true)
	var w := host.world
	w.power.auto_tick = false
	w.time_service.paused = true
	w.time_service.set_time(0.5)
	PowerTestHelper.spawn(w, "solar_panel", SOLAR_OFFSET)
	var cooker := PowerTestHelper.spawn(w, "field_cooker", Vector3.ZERO) as Machine
	var input := w.inventory.get_inventory(cooker.get_input_inventory_id())
	input.add("bio_paste", 2)
	input.add("water_bulb", 1)
	PowerTestHelper.advance(w, CONDENSER_SECONDS)
	var out := w.inventory.get_inventory(cooker.get_output_inventory_id())
	assert_eq(out.count_of("hearty_stew"), 1, "stew cooked")
	w.inventory.server_give(KEY, "hearty_stew", 1)
	var inv := w.inventory.get_player_inventory(KEY)
	var slot := -1
	for i in inv.size():
		if not inv.get_slot(i).is_empty() and str(inv.get_slot(i)["id"]) == "hearty_stew":
			slot = i
	w.inventory.request_consume(slot)
	await wait_physics_frames(2)
	assert_gt(float(w.survival.get_stats(KEY).get("well_fed", 0.0)), 0.0, "well fed after eating stew")
	var saved := w.survival.serialize()
	w.survival.deserialize(saved)
	assert_gt(float(w.survival.get_stats(KEY).get("well_fed", 0.0)), 0.0, "buff survives save/load")


func test_field_cooker_roasts_drifter_meat() -> void:
	var host := await start_host({}, KEY, true)
	var w := host.world
	w.power.auto_tick = false
	w.time_service.paused = true
	w.time_service.set_time(0.5)
	PowerTestHelper.spawn(w, "solar_panel", SOLAR_OFFSET)
	var cooker := PowerTestHelper.spawn(w, "field_cooker", Vector3.ZERO) as Machine
	w.inventory.get_inventory(cooker.get_input_inventory_id()).add("drifter_meat", 4)
	PowerTestHelper.advance(w, CONDENSER_SECONDS * 2.0)
	var out := w.inventory.get_inventory(cooker.get_output_inventory_id())
	assert_eq(out.count_of("drifter_roast"), 2, "two roasts from four cuts")
	var roast := Content.get_item("drifter_roast")
	var raw := Content.get_item("drifter_meat")
	assert_gt(float(roast.consume_effects["hunger"]), float(raw.consume_effects["hunger"]) * 2.0, "cooking is worth it")
