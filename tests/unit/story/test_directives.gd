extends NetTest
## DirectiveService: the escape pod's first-steps chain advances only from server events, in order,
## per player, and saves.

const KEY := "local:host"
const OUTSIDE := Vector3(300, 0, 300)


func _svc(host: Session) -> DirectiveService:
	return host.world.story.directives


func _current_id(host: Session, key: String = KEY) -> String:
	var d := _svc(host).get_current(key)
	return d.id if d != null else ""


## Moves the player out of every air pocket and lets SurvivalService report its stats (the event).
func _step_outside(host: Session, key: String = KEY) -> void:
	var p := host.world.players.get_player_by_key(key)
	p.global_position = Vector3(OUTSIDE.x, host.world.get_height(OUTSIDE.x, OUTSIDE.z) + 1.0, OUTSIDE.z)
	assert_false(host.world.is_breathable(p.global_position), "test spot is outside the air")
	host.world.survival.server_apply_effects(key, {})


func _slot_of(host: Session, item_id: String, key: String = KEY) -> int:
	var inv := host.world.inventory.get_player_inventory(key)
	for i in inv.size():
		if str(inv.get_slot(i).get("id", "")) == item_id:
			return i
	return -1


func test_chain_data_is_valid() -> void:
	var chain := DirectiveChain.load_dir()
	assert_eq(chain.size(), 10)
	assert_eq(DirectiveChain.validate(chain), PackedStringArray())
	assert_eq(chain[0].kind, DirectiveDef.KIND_LEAVE_AIR, "starts by stepping out of the pod")
	assert_eq(chain.back().kind, DirectiveDef.KIND_LOG, "ends on the signal survey")
	for d: DirectiveDef in chain:
		assert_ne(d.display_name, "", "%s has a PDA title" % d.id)
		assert_ne(d.description, "", "%s has a PDA entry" % d.id)
		assert_true(d.text.length() <= 48 and not d.text.contains("["), "%s is a short lead" % d.id)
		for word: String in [" I ", " I'M ", " MY "]:
			assert_false((" " + d.text + " ").contains(word), "%s: the pod speaks, not the player" % d.id)


func test_chain_pois_exist() -> void:
	var host := await start_host({}, KEY, true)
	var names := host.world.environment.get_poi_names()
	for d: DirectiveDef in _svc(host).chain:
		if d.poi != "":
			assert_true(names.has(d.poi), "%s points at POI %s" % [d.id, d.poi])


func test_full_chain_from_events() -> void:
	var host := await start_host({}, KEY, true)
	var svc := _svc(host)
	var w := host.world
	assert_true(svc.has_record(KEY), "record made on join")
	assert_eq(_current_id(host), "exit_pod")
	w.survival.server_apply_effects(KEY, {})
	assert_eq(_current_id(host), "exit_pod", "still inside the pod's air")
	_step_outside(host)
	assert_eq(_current_id(host), "craft_scanner")
	w.inventory.server_give(KEY, "scrap_metal", 2)
	w.inventory.server_give(KEY, "plant_fiber", 1)
	assert_eq(w.crafting.server_craft(KEY, "scanner", "pod_fabricator"), "")
	assert_eq(_current_id(host), "scan_fabricator")
	w.unlocks.server_unlock(KEY, "bp_fabricator")
	assert_eq(_current_id(host), "salvage_materials")
	w.inventory.server_give(KEY, "scrap_metal", 2)
	var def := svc.get_current(KEY)
	assert_eq(svc.get_progress(KEY, def), Vector2i(2, 7))
	w.inventory.server_give(KEY, "plant_fiber", 3)
	# Fibre twisted into rope still counts: it was received while the step was active.
	assert_true(w.inventory.server_take(InventoryService.player_inv_id(KEY), {"plant_fiber": 3}))
	assert_eq(svc.get_progress(KEY, def), Vector2i(5, 7))
	w.inventory.server_give(KEY, "stone", 2)
	assert_eq(_current_id(host), "craft_pickaxe")
	w.inventory.server_give(KEY, "rope", 1)
	w.inventory.server_give(KEY, "scrap_metal", 2)
	w.inventory.server_give(KEY, "stone", 2)
	assert_eq(w.crafting.server_craft(KEY, "pickaxe", "pod_fabricator"), "")
	assert_eq(_current_id(host), "find_water")
	w.inventory.server_give(KEY, "water_bulb", 1)
	assert_eq(_current_id(host), "drink_water")
	w.inventory.request_consume(_slot_of(host, "ration_bar"))
	assert_eq(_current_id(host), "drink_water", "food does not count for the hydration step")
	w.inventory.request_consume(_slot_of(host, "water_pouch"))
	assert_eq(_current_id(host), "craft_builder")
	w.inventory.server_give(KEY, "build_tool", 1)
	assert_eq(_current_id(host), "build_fabricator")
	w.building.server_place("fabricator", Transform3D(Basis.IDENTITY, Vector3(15, 1, 15)), KEY)
	await wait_physics_frames(2)
	assert_eq(_current_id(host), "survey_signal")
	w.story.server_grant_log(KEY, "survey_monolith")
	assert_true(svc.is_chain_complete(KEY))
	assert_eq(svc.get_current_index(KEY), svc.chain.size())


func test_steps_complete_in_order_and_cascade() -> void:
	var host := await start_host({}, KEY, true)
	var w := host.world
	var completed: Array[String] = []
	_svc(host).directive_completed.connect(func(_k: String, id: String) -> void: completed.append(id))
	# Done ahead of time: nothing moves until the current step is done...
	w.unlocks.server_unlock(KEY, "bp_fabricator")
	w.inventory.server_give(KEY, "scanner", 1)
	w.inventory.server_give(KEY, "pickaxe", 1)
	assert_eq(_current_id(host), "exit_pod")
	# ...then everything already satisfied is skipped at once.
	_step_outside(host)
	assert_eq(completed, ["exit_pod", "craft_scanner", "scan_fabricator"] as Array[String])
	assert_eq(_current_id(host), "salvage_materials", "carried pickaxe does not count as salvage")
	w.inventory.server_give(KEY, "scrap_metal", 2)
	w.inventory.server_give(KEY, "stone", 2)
	w.inventory.server_give(KEY, "plant_fiber", 3)
	assert_eq(_current_id(host), "find_water", "the pickaxe already carried completes the craft step")


func test_events_for_other_steps_are_ignored() -> void:
	var host := await start_host({}, KEY, true)
	var w := host.world
	w.inventory.server_give(KEY, "water_bulb", 1)
	w.inventory.request_consume(_slot_of(host, "water_pouch"))
	assert_eq(_current_id(host), "exit_pod")
	assert_false(_svc(host).server_complete(KEY, "nope"))
	assert_true(_svc(host).server_complete(KEY, "exit_pod"))
	assert_false(_svc(host).server_complete(KEY, "exit_pod"), "idempotent")


func test_serialize_roundtrip() -> void:
	var host := await start_host({}, KEY, true)
	var svc := _svc(host)
	svc.server_complete(KEY, "exit_pod")
	svc.server_complete(KEY, "craft_scanner")
	svc.server_complete(KEY, "scan_fabricator")
	host.world.inventory.server_give(KEY, "stone", 1)
	svc.server_complete("local:friend", "survey_signal")
	var data: Dictionary = JSON.parse_string(JSON.stringify(host.world.story.serialize()))
	svc.records.clear()
	svc.team_done.clear()
	host.world.story.deserialize(data)
	assert_eq(_current_id(host), "salvage_materials")
	assert_eq(svc.get_item_progress(KEY, svc.get_current(KEY), "stone"), 1)
	assert_true(svc.is_done(KEY, "survey_signal"), "shared step done by a teammate")
	# Older saves have no directives: everyone starts the chain.
	host.world.story.deserialize({"logs": {}})
	assert_false(svc.has_record(KEY))


func test_old_completed_chain_keeps_team_credit_without_skipping_current_builder_step() -> void:
	var host := await start_host({}, KEY, true)
	var svc := _svc(host)
	var personal := ["exit_pod", "scan_fabricator", "salvage_materials", "craft_pickaxe", "find_water", "drink_water"]
	var data := {"players": {KEY: {"done": personal}}, "team": ["survey_signal"]}
	svc.deserialize(data)
	assert_true(svc.is_chain_complete(KEY))
	svc.deserialize(svc.serialize())
	assert_true(svc.is_chain_complete(KEY))
	personal.append("craft_scanner")
	svc.deserialize(data)
	assert_eq(_current_id(host), "craft_builder", "a current co-op save still requires the builder")
