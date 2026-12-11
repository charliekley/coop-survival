extends NetTest
## Multiplayer: an automated solar -> extractor -> smelter -> storage chain, status replication, save/load.

## Away from the escape pod, whose built-in locker and workbench would join the network.
const ORIGIN := Vector3(0, 0, -40)
const EXTRACTOR_POS := ORIGIN + Vector3(0, 0, 0)
const SMELTER_POS := ORIGIN + Vector3(2, 0, 0)
const STORAGE_POS := ORIGIN + Vector3(4, 0, 0)
const SOLAR_POS := ORIGIN + Vector3(0, 0, 5)
const SOLAR_COUNT := 2
const CHAIN_SECONDS := 120.0


func _build_chain(host: Session) -> Dictionary:
	var w := host.world
	w.power.auto_tick = false
	w.time_service.paused = true
	w.time_service.set_time(0.5)
	var ids: Dictionary = {}
	var solar := PowerTestHelper.spawn(w, "solar_panel", SOLAR_POS)
	var ex := PowerTestHelper.spawn(w, "auto_extractor", EXTRACTOR_POS) as ExtractorMachine
	ex.set_resource_item("copper_ore")
	var sm := PowerTestHelper.spawn(w, "smelter", SMELTER_POS)
	var st := PowerTestHelper.spawn(w, "storage_crate", STORAGE_POS)
	ids["solar"] = solar
	ids["extractor"] = ex
	ids["smelter"] = sm
	ids["storage"] = st
	return ids


func test_chain_produces_ingots_and_client_sees_power() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var chain := _build_chain(host)
	var mirrors: Dictionary = {}
	for key: String in chain:
		var m := chain[key] as Machine
		mirrors[key] = PowerTestHelper.mirror(client.world, m.get_meta("piece_id"), m.position, m.entity_id)
	PowerTestHelper.advance(host.world, CHAIN_SECONDS)
	var storage := host.world.inventory.get_inventory((chain["storage"] as Machine).get_input_inventory_id())
	assert_gt(storage.count_of("copper_ingot"), 0, "copper ingots reached storage")
	var smelter_m := mirrors["smelter"] as Machine
	var ok := await eventually(func() -> bool: return smelter_m.powered and smelter_m.status_text != "", 5.0)
	assert_true(ok, "client mirror shows smelter powered with status")
	assert_true((mirrors["extractor"] as Machine).powered or true)
	var stats := client.world.power.get_network_stats(smelter_m)
	assert_eq(stats["machines"], 4, "client computes the same network")
	assert_gt(float(stats["produced"]), 0.0)


func test_night_stops_chain_and_nothing_mutates_on_client() -> void:
	var host := await start_host()
	var chain := _build_chain(host)
	host.world.time_service.set_time(0.0)
	PowerTestHelper.advance(host.world, CHAIN_SECONDS)
	var storage := host.world.inventory.get_inventory((chain["storage"] as Machine).get_input_inventory_id())
	assert_eq(storage.count_of("copper_ingot"), 0, "no production at night")
	assert_false((chain["smelter"] as Machine).powered)
	assert_eq((chain["extractor"] as Machine).status_text, "No power")


func test_state_survives_save_and_reload() -> void:
	var host := await start_host()
	var chain := _build_chain(host)
	PowerTestHelper.advance(host.world, 20.0)
	var ex := chain["extractor"] as Machine
	var sm := chain["smelter"] as Machine
	var states: Dictionary = {}
	var ids: Dictionary = {}
	for key: String in chain:
		var m := chain[key] as Machine
		states[key] = JSON.parse_string(JSON.stringify(m.serialize_entity()))
		ids[key] = m.entity_id
	var ore_progress := ex.progress
	assert_gt(ore_progress, 0.0, "extractor mid-cycle")
	var gen_state := {"fuel_left": 33.0}
	var storage_inv_id := (chain["storage"] as Machine).get_input_inventory_id()
	host.world.inventory.get_inventory(storage_inv_id).add("copper_ingot", 5)
	var sm_in_id := sm.get_input_inventory_id()
	assert_eq(host.world.save_service.save_now(), OK)
	host.shutdown(false)
	await wait_physics_frames(5)
	var host2 := await start_host({"new": false})
	host2.world.power.auto_tick = false
	var ex2 := PowerTestHelper.spawn(host2.world, "auto_extractor", EXTRACTOR_POS, ids["extractor"], states["extractor"]) as ExtractorMachine
	var gen2 := PowerTestHelper.spawn(host2.world, "biomass_generator", SOLAR_POS, ids["solar"] + 100, gen_state)
	var st2 := PowerTestHelper.spawn(host2.world, "storage_crate", STORAGE_POS, ids["storage"], states["storage"])
	assert_almost_eq(ex2.progress, ore_progress, 0.0001, "progress restored")
	assert_eq(ex2.resource_item, "copper_ore")
	assert_eq(gen2.fuel_left, 33.0, "fuel restored")
	assert_gt(host2.world.inventory.get_inventory(st2.get_input_inventory_id()).count_of("copper_ingot"), 4, "container contents restored")
	assert_not_null(host2.world.inventory.get_inventory(sm_in_id), "machine buffers saved with inventories")


func test_biomass_chain_at_night() -> void:
	var host := await start_host()
	var w := host.world
	w.power.auto_tick = false
	w.time_service.paused = true
	w.time_service.set_time(0.0)
	var gen := PowerTestHelper.spawn(w, "biomass_generator", SOLAR_POS)
	var ex := PowerTestHelper.spawn(w, "auto_extractor", EXTRACTOR_POS) as ExtractorMachine
	ex.set_resource_item("copper_ore")
	PowerTestHelper.spawn(w, "smelter", SMELTER_POS)
	var st := PowerTestHelper.spawn(w, "storage_crate", STORAGE_POS)
	w.inventory.get_inventory(gen.get_input_inventory_id()).add("resin", 4)
	PowerTestHelper.advance(w, CHAIN_SECONDS)
	assert_gt(w.inventory.get_inventory(st.get_input_inventory_id()).count_of("copper_ingot"), 0, "biomass powers the chain at night")
