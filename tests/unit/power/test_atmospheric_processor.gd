extends NetTest
## Atmospheric Processor: which gas where, storm and cover, canisters in and out, the recipes that use
## them, saving, and what a client sees.

const KEY := "local:host"
const FAR := Vector3(0, 0, -60)


func _solo() -> Session:
	var host := await start_host({}, KEY, true)
	host.world.power.auto_tick = false
	host.world.time_service.paused = true
	host.world.time_service.set_time(0.5)
	return host


## A spot well inside `biome`, on the ground.
func _spot(w: World, biome: String) -> Vector3:
	var size := w.environment.get_world_size() * 0.4
	for i in 4000:
		var a := i * 2.399963
		var r := size * sqrt(i / 4000.0)
		var at := Vector3(cos(a) * r, 0, sin(a) * r)
		if w.environment.get_biome_id(at.x, at.z) == biome and not w.environment.is_near_vent(at, 12.0):
			at.y = w.get_height(at.x, at.z)
			return at
	fail_test("no spot in " + biome)
	return Vector3.ZERO


func _rig(w: World, at: Vector3) -> AtmosphericProcessor:
	var m := PowerTestHelper.spawn(w, "atmospheric_processor", at) as AtmosphericProcessor
	PowerTestHelper.spawn(w, "solar_panel", at + Vector3(3, 0, 0))
	return m


func _feed(w: World, m: Machine, n: int) -> void:
	w.inventory.get_inventory(m.get_input_inventory_id()).add("gas_canister", n)


func _out(w: World, m: Machine, item: String) -> int:
	return w.inventory.get_inventory(m.get_output_inventory_id()).count_of(item)


func test_place_decides_the_gas_and_danger_pays() -> void:
	var w := (await _solo()).world
	var def := Content.get_machine("atmospheric_processor")
	var want := {"meadow": "argon_canister", "grove": "methane_canister", "badlands": "argon_canister", "barrens": "argon_canister"}
	var rate: Dictionary = {}
	for biome: String in want:
		var air := AtmosphericProcessor.sample_air(w, def, _spot(w, biome))
		assert_eq(air["gas"], want[biome], biome)
		rate[biome] = air["rate"]
	assert_gt(rate["barrens"], rate["badlands"])
	assert_gt(rate["badlands"], rate["meadow"], "safe ground is the slow option")
	var vent := w.environment.get_vent_sites()[0]
	assert_eq(AtmosphericProcessor.sample_air(w, def, vent)["gas"], "vapor_canister")
	assert_true(w.survival.get_hazards_at(vent, true).has("heat"), "vapour means working in the heat")
	w.time_service.server_set_storm(StormCycle.Phase.STORM)
	assert_almost_eq(float(AtmosphericProcessor.sample_air(w, def, _spot(w, "barrens"))["rate"]), float(rate["barrens"]) * 2.0, 0.001)
	assert_string_contains(AtmosphericProcessor.placement_hint(w, def, vent), "Vapour")
	assert_eq(AtmosphericProcessor.placement_hint(w, Content.get_machine("smelter"), vent), "")


func test_fills_canisters_at_the_shown_rate() -> void:
	var w := (await _solo()).world
	var m := _rig(w, _spot(w, "grove") + Vector3.UP * 30)
	w.power.tick(0.1)
	assert_eq(m.status_text, "Insert empty canisters")
	assert_eq(m.demand_now, 0.0, "idle draws nothing")
	_feed(w, m, 3)
	assert_almost_eq(m.seconds_per_canister(), 75.0, 0.01)
	PowerTestHelper.advance(w, 74.0)
	assert_eq(_out(w, m, "methane_canister"), 0)
	assert_string_contains(m.status_text, "Methane at 100%")
	PowerTestHelper.advance(w, 2.0)
	assert_eq(_out(w, m, "methane_canister"), 1)
	PowerTestHelper.advance(w, 200.0)
	assert_eq(_out(w, m, "methane_canister"), 3)
	assert_eq(w.inventory.get_inventory(m.get_input_inventory_id()).count_of("gas_canister"), 0, "one bottle per fill")
	assert_eq(m.status_text, "Insert empty canisters")
	assert_eq(m.link_input_for("stone"), "", "links feed it canisters only")
	assert_ne(m.link_input_for("gas_canister"), "")
	assert_string_contains(m.get_detail_text(), "Methane 100%")


func test_cover_power_and_full_output_stop_it_without_losing_progress() -> void:
	var w := (await _solo()).world
	var at := _spot(w, "barrens") + Vector3.UP * 30
	var m := _rig(w, at)
	_feed(w, m, 5)
	PowerTestHelper.advance(w, 30.0)
	var done := m.progress
	assert_gt(done, 0.3)
	w.time_service.set_time(0.0)
	PowerTestHelper.advance(w, 20.0)
	assert_eq(m.status_text, "No power")
	assert_eq(m.progress, done)
	w.time_service.set_time(0.5)
	var roof := StaticBody3D.new()
	roof.collision_layer = Machine.LAYER_STRUCTURE
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(4, 0.2, 4)
	roof.add_child(shape)
	roof.position = at + Vector3.UP * 4
	w.entities.add_child(roof)
	await wait_physics_frames(2)
	PowerTestHelper.advance(w, 5.0)
	assert_eq(m.status_text, "Intake covered: needs open sky")
	assert_eq(m.demand_now, 0.0)
	assert_eq(m.progress, done)
	roof.free()
	await wait_physics_frames(2)
	var out := w.inventory.get_inventory(m.get_output_inventory_id())
	for i in out.size():
		out.set_slot(i, "stone", 1)
	PowerTestHelper.advance(w, 3.0)
	assert_eq(m.status_text, "Output full")
	var copy := PowerTestHelper.spawn(w, "atmospheric_processor", at + Vector3(0, 0, 9), 0, m.serialize_entity())
	assert_eq(copy.progress, done, "saved")


func test_gas_recipes_pay_and_return_the_bottle() -> void:
	for id: String in ["argon_titanium", "argon_umbral", "methane_polymer", "vapor_acid", "vapor_heat_core"]:
		var r := Content.get_recipe(id)
		assert_eq(int(r.outputs.get("gas_canister", 0)), 1, id + " hands the bottle back")
		assert_eq(PdaCatalog.output_id(r), r.outputs.keys()[0])
		assert_ne(PdaCatalog.output_id(r), "gas_canister", "listed under what it makes")
	var w := (await _solo()).world
	var furnace := PowerTestHelper.spawn(w, "arc_furnace", FAR)
	w.power.vent_provider = func(_p: Vector3, _r: float) -> bool: return true
	PowerTestHelper.spawn(w, "geothermal_tap", FAR + Vector3(5, 0, 0))
	var feed := w.inventory.get_inventory(furnace.get_input_inventory_id())
	feed.add("titanium_ore", 4)
	feed.add("argon_canister", 1)
	PowerTestHelper.advance(w, 25.0)
	assert_eq(_out(w, furnace, "titanium_ingot"), 3, "two shielded, then one plain")
	assert_eq(_out(w, furnace, "gas_canister"), 1)


func test_client_sees_gas_and_rate() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var w := host.world
	w.power.auto_tick = false
	var at := _spot(w, "grove") + Vector3.UP * 30
	var m := w.power.get_machine(w.building.server_place("atmospheric_processor", Transform3D(Basis(), at))) as AtmosphericProcessor
	PowerTestHelper.advance(w, 1.0)
	assert_true(await eventually(func() -> bool:
		var seen := client.world.power.get_machine(m.entity_id) as AtmosphericProcessor
		return seen != null and seen.gas_item == "methane_canister" and seen.rate_pct == m.rate_pct, 5.0))
