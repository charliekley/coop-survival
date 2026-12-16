extends NetTest
## Base-building tech (docs/design/TECH_TREE.md): processors run on power and stop without it, wind
## and geothermal rules, the power cell charger, assembler / transfer link / sorter logistics, recipes.

const FAR := Vector3(0, 0, -70)
const VENT := FAR + Vector3(0, 0, 0)


func _solo() -> Session:
	var host := await start_host({}, "local:host", true)
	host.world.power.auto_tick = false
	host.world.time_service.paused = true
	host.world.time_service.set_time(0.5)
	return host


func _vent_here(w: World) -> void:
	w.power.vent_provider = func(pos: Vector3, radius: float) -> bool:
		return Vector2(pos.x - VENT.x, pos.z - VENT.z).length() <= radius


func _inv(w: World, id: String) -> Inventory:
	return w.inventory.get_inventory(id)


func test_new_recipes_and_stations_are_valid() -> void:
	for id: String in ["smelt_glass", "smelt_silicon", "smelt_titanium", "heat_core", "umbral_alloy", "biofuel",
			"biofuel_spores", "fertilizer", "polymer", "battery_acid", "titanium_plate", "composite_plate",
			"battery_cell", "power_cell"]:
		var r := Content.get_recipe(id)
		assert_not_null(r, id)
		assert_eq(r.validate(Content).size(), 0, "%s validates" % id)
	var stations := {}
	for m: MachineDef in Content.machines.values():
		stations[m.station] = true
	for r: RecipeDef in Content.recipes.values():
		assert_true(r.station == "hand" or stations.has(r.station), "%s is made at a real station (%s)" % [r.id, r.station])
	assert_true(Content.get_recipe("circuit_board").inputs.has("silicon"), "circuit boards need silicon")
	assert_false(Content.get_recipe("circuit_board").inputs.has("glow_crystal"), "and no barrens crystal")
	assert_eq(Content.get_recipe("smelt_silicon").requires_blueprint, "", "silicon is meadow-tier (quartz + stone)")
	for bp: String in ["bp_chemistry", "bp_metallurgy", "bp_geothermal", "bp_logistics"]:
		var found := false
		for s: ScannableDef in Content.scannables.values():
			found = found or s.unlocks_blueprints.has(bp)
		assert_true(found, "%s comes from a scannable" % bp)
	for key: Dictionary in ScanProps.LAYOUT:
		assert_not_null(Content.get_scannable(str(key["id"])), str(key["id"]))


func test_processors_run_with_power_and_stop_without() -> void:
	var host := await _solo()
	var w := host.world
	_vent_here(w)
	var geo := PowerTestHelper.spawn(w, "geothermal_tap", VENT)
	var furnace := PowerTestHelper.spawn(w, "arc_furnace", FAR + Vector3(3, 0, 0))
	var bio := PowerTestHelper.spawn(w, "bioreactor", FAR + Vector3(0, 0, 3))
	var lab := PowerTestHelper.spawn(w, "chem_lab", FAR + Vector3(-3, 0, 0))
	_inv(w, furnace.get_input_inventory_id()).add("titanium_ore", 4)
	_inv(w, bio.get_input_inventory_id()).add("plant_fiber", 8)
	_inv(w, lab.get_input_inventory_id()).add("sulfur", 2)
	_inv(w, lab.get_input_inventory_id()).add("filtered_water", 1)
	PowerTestHelper.advance(w, 40.0)
	assert_true(geo.powered, "geothermal on its vent")
	assert_eq(_inv(w, furnace.get_output_inventory_id()).count_of("titanium_ingot"), 2, "arc furnace smelts titanium")
	assert_eq(_inv(w, bio.get_output_inventory_id()).count_of("biofuel"), 2, "bioreactor makes biofuel")
	assert_eq(_inv(w, lab.get_output_inventory_id()).count_of("battery_acid"), 1, "chem lab makes battery acid")
	# Without power nothing happens.
	w.power.vent_provider = func(_p: Vector3, _r: float) -> bool: return false
	_inv(w, furnace.get_input_inventory_id()).add("titanium_ore", 2)
	PowerTestHelper.advance(w, 40.0)
	assert_false(furnace.powered, "no vent, no power")
	assert_eq(_inv(w, furnace.get_output_inventory_id()).count_of("titanium_ingot"), 2, "stopped without power")
	assert_eq(furnace.status_text, "No power")


func test_geothermal_placement_needs_a_vent() -> void:
	var host := await _solo()
	var w := host.world
	var piece := Content.get_build_piece("geothermal_tap")
	_vent_here(w)
	assert_eq(MachinePlacement.check(w, piece, Transform3D(Basis(), VENT)), "", "allowed on the vent")
	assert_ne(MachinePlacement.check(w, piece, Transform3D(Basis(), VENT + Vector3(40, 0, 0))), "", "refused away from it")
	assert_eq(MachinePlacement.check(w, Content.get_build_piece("wind_turbine"), Transform3D(Basis(), FAR)), "", "others anywhere")
	w.power.vent_provider = Callable()
	if not w.environment.has_method("is_near_vent"):
		assert_ne(MachinePlacement.check(w, piece, Transform3D(Basis(), VENT)), "", "no vent API: disallowed")


func test_wind_turbine_height_biome_and_gusts() -> void:
	var host := await _solo()
	var w := host.world
	var low := PowerTestHelper.spawn(w, "wind_turbine", FAR + Vector3(0, -20, 0)) as WindMachine
	var high := PowerTestHelper.spawn(w, "wind_turbine", FAR + Vector3(0, 40, 0)) as WindMachine
	assert_lt(low.height_factor(), high.height_factor(), "more wind up high")
	var seen: Array[float] = []
	for i in 12:
		PowerTestHelper.advance(w, 5.0, 5.0)
		seen.append(high.output_now)
	assert_gt(high.output_now, 0.0)
	assert_gt(seen.max() - seen.min(), 1.0, "output swings with the gusts")
	assert_true(high.powered)
	w.time_service.server_set_storm(StormCycle.Phase.STORM if "STORM" in StormCycle.Phase else 2, 100.0)
	if w.time_service.is_storm():
		assert_gt(high.storm_factor(), 1.0, "storms blow harder")
	var biome := str(w.environment.call("get_biome_id", high.global_position.x, high.global_position.z))
	assert_eq(high.biome_factor(), float((high.machine_def.params["biome_mult"] as Dictionary).get(biome, 1.0)))


func test_charger_stores_surplus_in_cells_and_covers_shortfall() -> void:
	var host := await _solo()
	var w := host.world
	var solar := PowerTestHelper.spawn(w, "solar_panel", FAR)
	var ch := PowerTestHelper.spawn(w, "power_cell_charger", FAR + Vector3(2, 0, 0)) as ChargerMachine
	var inv := _inv(w, ch.get_input_inventory_id())
	inv.add("power_cell_empty", 1)
	var e := ch.get_cell_energy()
	PowerTestHelper.advance(w, e / 40.0 + 10.0)
	assert_eq(inv.count_of("power_cell"), 1, "surplus charged the cell")
	assert_eq(inv.count_of("power_cell_empty"), 0)
	# Night: an oxygenator runs from the cell.
	w.time_service.set_time(0.0)
	var ox := PowerTestHelper.spawn(w, "oxygenator", FAR + Vector3(0, 0, 2))
	PowerTestHelper.advance(w, 5.0)
	assert_true(ox.powered, "the charged cell powers the base at night")
	assert_false(solar.powered)
	PowerTestHelper.advance(w, e / 10.0 + 10.0)
	assert_eq(inv.count_of("power_cell_empty"), 1, "drained cell is empty again")
	assert_false(ox.powered)


func test_assembler_crafts_from_linked_storage_into_storage() -> void:
	var host := await _solo()
	var w := host.world
	_vent_here(w)
	PowerTestHelper.spawn(w, "geothermal_tap", VENT)
	var asm := PowerTestHelper.spawn(w, "assembler", FAR + Vector3(3, 0, 0)) as AssemblerMachine
	var src := PowerTestHelper.spawn(w, "storage_crate", FAR + Vector3(5, 0, 0))
	_inv(w, src.get_input_inventory_id()).add("scrap_metal", 4)
	PowerTestHelper.advance(w, 10.0)
	assert_eq(asm.status_text, "Choose a recipe")
	assert_ne(asm.server_configure("local:host", {"recipe": "smelt_iron"}), "", "smelter recipes are not for the assembler")
	assert_eq(asm.server_configure("local:host", {"recipe": "metal_plate"}), "")
	assert_eq(asm.get_recipe_id(), "metal_plate")
	PowerTestHelper.advance(w, 60.0)
	var plates := _inv(w, src.get_input_inventory_id()).count_of("metal_plate") + _inv(w, asm.get_output_inventory_id()).count_of("metal_plate")
	assert_gt(plates, 0, "assembler made plates from the crate's scrap")
	assert_gt(_inv(w, src.get_input_inventory_id()).count_of("metal_plate"), 0, "and pushed them into the crate")
	assert_lt(_inv(w, src.get_input_inventory_id()).count_of("scrap_metal"), 4, "scrap used up")


func test_transfer_link_moves_items_between_machines() -> void:
	var host := await _solo()
	var w := host.world
	_vent_here(w)
	PowerTestHelper.spawn(w, "geothermal_tap", VENT)
	var a := PowerTestHelper.spawn(w, "storage_crate", FAR + Vector3(8, 0, 0))
	var smelter := PowerTestHelper.spawn(w, "smelter", FAR + Vector3(14, 0, 0))
	var link := PowerTestHelper.spawn(w, "transfer_link", FAR + Vector3(11, 0, 0)) as TransferLinkMachine
	assert_eq(link.server_configure("local:host", {"from": a.entity_id, "to": smelter.entity_id, "item": ""}), "")
	assert_ne(link.server_configure("local:host", {"from": a.entity_id, "to": a.entity_id}), "", "two ends")
	_inv(w, a.get_input_inventory_id()).add("iron_ore", 3)
	_inv(w, a.get_input_inventory_id()).add("plant_fiber", 2)
	PowerTestHelper.advance(w, 4.0)
	assert_true(link.powered, "link on the network")
	assert_eq(_inv(w, a.get_input_inventory_id()).count_of("iron_ore"), 0, "ore moved")
	assert_gt(_inv(w, smelter.get_input_inventory_id()).count_of("iron_ore") + _inv(w, smelter.get_output_inventory_id()).count_of("iron_ingot") + (1 if smelter.progress > 0.0 else 0), 0)
	assert_eq(_inv(w, a.get_input_inventory_id()).count_of("plant_fiber"), 2, "the smelter has no use for fibre: kept")
	link.server_configure("local:host", {"from": smelter.entity_id, "to": a.entity_id, "item": "iron_ingot"})
	PowerTestHelper.advance(w, 40.0)
	assert_gt(_inv(w, a.get_input_inventory_id()).count_of("iron_ingot"), 0, "ingots carried back to the crate")


func test_sorter_routes_by_filter() -> void:
	var host := await _solo()
	var w := host.world
	_vent_here(w)
	PowerTestHelper.spawn(w, "geothermal_tap", VENT)
	var sorter := PowerTestHelper.spawn(w, "auto_sorter", FAR + Vector3(3, 0, 0)) as SorterMachine
	var ores := PowerTestHelper.spawn(w, "storage_crate", FAR + Vector3(5, 0, 2))
	var rest := PowerTestHelper.spawn(w, "storage_crate", FAR + Vector3(5, 0, -2))
	var ingots := PowerTestHelper.spawn(w, "storage_crate", FAR + Vector3(1, 0, 3))
	assert_eq(sorter.server_configure("local:host", {"rules": [
		{"crate": ores.entity_id, "filter": "iron_ore"},
		{"crate": ingots.entity_id, "filter": "cat:%d" % ItemDef.Category.REFINED},
		{"crate": rest.entity_id, "filter": "*"},
	]}), "")
	assert_ne(sorter.server_configure("local:host", {"rules": [{"crate": 999999, "filter": "*"}]}), "", "far crate refused")
	var inv := _inv(w, sorter.get_input_inventory_id())
	inv.add("iron_ore", 3)
	inv.add("copper_ingot", 2)
	inv.add("stone", 4)
	PowerTestHelper.advance(w, 10.0)
	assert_true(inv.is_empty(), "everything sorted")
	assert_eq(_inv(w, ores.get_input_inventory_id()).count_of("iron_ore"), 3)
	assert_eq(_inv(w, ingots.get_input_inventory_id()).count_of("copper_ingot"), 2)
	assert_eq(_inv(w, rest.get_input_inventory_id()).count_of("stone"), 4)
