extends NetTest
## CraftingService validation, queue and delivery (solo host).

const KEY := "local:host"


func _solo() -> Session:
	return await start_host({}, KEY, true)


func test_hand_craft_instant_server_craft() -> void:
	var host := await _solo()
	var w := host.world
	w.inventory.server_give(KEY, "plant_fiber", 3)
	assert_eq(w.crafting.server_craft(KEY, "rope"), "")
	var inv := w.inventory.get_player_inventory(KEY)
	assert_eq(inv.count_of("plant_fiber"), 0)
	assert_eq(inv.count_of("rope"), 1)


func test_validation_reasons() -> void:
	var host := await _solo()
	var c := host.world.crafting
	assert_eq(c.check_craft(KEY, "nope"), "Unknown recipe")
	assert_eq(c.check_craft(KEY, "rope"), "Missing materials")
	assert_eq(c.check_craft(KEY, "o2_tank", "fabricator"), "Recipe locked")
	host.world.unlocks.server_unlock(KEY, "bp_o2_tank")
	assert_ne(c.check_craft(KEY, "o2_tank", "hand"), "", "wrong station")
	assert_eq(c.check_craft(KEY, "o2_tank", "fabricator"), "Missing materials")


func test_queue_limit_and_timed_delivery() -> void:
	var host := await _solo()
	var w := host.world
	var max_q := w.crafting.config.max_queue
	w.inventory.server_give(KEY, "plant_fiber", 3 * (max_q + 1))
	for i: int in max_q:
		assert_eq(w.crafting.server_enqueue(KEY, "rope", "hand"), "", "queued %d" % i)
	assert_eq(w.crafting.server_enqueue(KEY, "rope", "hand"), "Craft queue full")
	var inv := w.inventory.get_player_inventory(KEY)
	assert_eq(inv.count_of("rope"), 0, "outputs wait for craft_time")
	assert_eq(inv.count_of("plant_fiber"), 3, "inputs taken at once")
	var finished := [0]
	w.crafting.craft_finished.connect(func(_k: String, _r: String) -> void: finished[0] += 1)
	var ok := await eventually(func() -> bool: return finished[0] == max_q, 12.0)
	assert_true(ok, "all crafts finish")
	assert_eq(inv.count_of("rope"), max_q)
	assert_eq(w.crafting.get_queue(KEY).size(), 0)


func test_station_request_needs_entity() -> void:
	var host := await _solo()
	var w := host.world
	host.world.unlocks.server_unlock(KEY, "bp_o2_tank")
	var reasons: Array[String] = []
	w.crafting.craft_failed.connect(func(_k: String, _r: String, why: String) -> void: reasons.append(why))
	w.crafting.request_craft("o2_tank", 0)
	w.crafting.request_craft("o2_tank", 9999)
	assert_eq(reasons.size(), 2)
	assert_eq(reasons[0], "Needs a fabricator")
	assert_eq(reasons[1], "Station not found")


func test_queue_serializes() -> void:
	var host := await _solo()
	var w := host.world
	w.inventory.server_give(KEY, "plant_fiber", 3)
	w.crafting.server_enqueue(KEY, "rope", "hand")
	var data := w.crafting.serialize()
	w.crafting.queues.clear()
	w.crafting.deserialize(JSON.parse_string(JSON.stringify(data)))
	assert_eq(w.crafting.get_queue(KEY).size(), 1)


func test_available_recipes_respect_unlocks() -> void:
	var host := await _solo()
	var c := host.world.crafting
	var ids: Array[String] = []
	for r: RecipeDef in c.get_available_recipes(KEY, "fabricator"):
		ids.append(r.id)
	assert_false(ids.has("o2_tank"))
	host.world.unlocks.server_unlock(KEY, "bp_o2_tank")
	ids.clear()
	for r: RecipeDef in c.get_available_recipes(KEY, "fabricator"):
		ids.append(r.id)
	assert_true(ids.has("o2_tank"))


func test_fabrication_tiers_are_cumulative_and_specialists_stay_separate() -> void:
	var host := await _solo()
	var w := host.world
	var c := w.crafting
	var inv := w.inventory.get_player_inventory(KEY)
	assert_eq(inv.count_of("scanner"), 0)
	assert_eq(inv.count_of("ration_bar"), 2)
	assert_eq(inv.count_of("water_pouch"), 2)
	for name: String in Content.blueprints:
		w.unlocks.server_unlock(KEY, name)
	var hand := c.get_available_recipes(KEY, "hand")
	var pod := c.get_available_recipes(KEY, "pod_fabricator")
	var full := c.get_available_recipes(KEY, "fabricator")
	for recipe: RecipeDef in hand:
		assert_has(pod, recipe)
	for recipe: RecipeDef in pod:
		assert_has(full, recipe)
		assert_lt(c.duration(recipe, "fabricator"), recipe.craft_time)
	for id: String in ["scanner", "pickaxe", "build_tool"]:
		assert_has(pod, Content.get_recipe(id))
		assert_false(hand.has(Content.get_recipe(id)))
	assert_false(pod.has(Content.get_recipe("metal_plate")))
	assert_has(full, Content.get_recipe("metal_plate"))
	assert_false(full.has(Content.get_recipe("smelt_iron")))
	w.inventory.server_give(KEY, "scrap_metal", 4)
	w.inventory.server_give(KEY, "plant_fiber", 1)
	c.request_craft("scanner")
	assert_true(c.get_queue(KEY).is_empty(), "no station, no scanner")
	var bench: int = w.building.get_pod_fixtures()["pod_workbench"]
	c.request_craft("metal_plate", bench)
	assert_true(c.get_queue(KEY).is_empty(), "pod cannot make plates")
	assert_eq(inv.count_of("scrap_metal"), 4)
	var pos := w.get_local_player().global_position
	var fab := w.building.server_place("fabricator", Transform3D(Basis.IDENTITY, pos + Vector3.RIGHT * 2.0), KEY)
	await wait_physics_frames(3)
	c.request_craft("scanner", fab)
	c.request_craft("metal_plate", fab)
	assert_eq(c.get_queue(KEY).size(), 2)
	assert_eq(inv.count_of("scrap_metal"), 0)


func test_cancel_is_owned_once_only_and_survives_restore() -> void:
	var host := await _solo()
	var w := host.world
	var c := w.crafting
	w.inventory.server_give(KEY, "plant_fiber", 6)
	for i in 2:
		assert_eq(c.server_enqueue(KEY, "rope", "hand"), "")
	var ticket := int(c.get_queue(KEY)[1].ticket)
	assert_false(c.server_cancel("other", ticket))
	assert_true(c.server_cancel(KEY, ticket))
	assert_false(c.server_cancel(KEY, ticket))
	assert_eq(w.inventory.get_player_inventory(KEY).count_of("plant_fiber"), 3)
	c.deserialize(c.serialize())
	c._physics_process(0.01)
	assert_true(c.server_cancel(KEY, c.get_queue(KEY)[0].ticket))
	assert_true(c.get_queue(KEY).is_empty())
	assert_eq(w.inventory.get_player_inventory(KEY).count_of("plant_fiber"), 6)


func test_compound_print_and_refund() -> void:
	var host := await _solo()
	var w := host.world
	var c := w.crafting
	var inv := w.inventory.get_player_inventory(KEY)
	inv.clear()
	var cost := {"scrap_metal":2, "stone":2, "plant_fiber":3}
	for id: String in cost:
		w.inventory.server_give(KEY, id, cost[id])
	var bench: int = w.building.get_pod_fixtures()["pod_workbench"]
	var plan := c.plan_parts(KEY, "pickaxe", "pod_fabricator", inv.count_of)
	assert_eq(plan.paid, cost)
	assert_eq(plan.seconds, 3.0)
	c.request_with_parts("pickaxe", bench, {"plant_fiber":1})
	assert_true(c.get_queue(KEY).is_empty())
	c.request_with_parts("pickaxe", bench, cost)
	assert_eq(c.get_queue(KEY).size(), 1)
	assert_true(inv.is_empty())
	c.deserialize(c.serialize())
	assert_true(c.server_cancel(KEY, c.get_queue(KEY)[0].ticket))
	assert_true(inv.has_items(cost))
	c.request_with_parts("pickaxe", bench, cost)
	c._physics_process(3.1)
	assert_eq(inv.count_of("pickaxe"), 1)
	assert_eq(inv.count_of("rope"), 0)


func test_move_waiting_job_to_next() -> void:
	var host := await _solo()
	var w := host.world
	var c := w.crafting
	w.inventory.server_give(KEY, "plant_fiber", 9)
	for i in 3:
		assert_eq(c.server_enqueue(KEY, "rope", "hand"), "")
	var first := int(c.get_queue(KEY)[0].ticket)
	var last := int(c.get_queue(KEY)[2].ticket)
	c.request_next(last)
	assert_eq(c.get_queue(KEY)[0].ticket, first)
	assert_eq(c.get_queue(KEY)[1].ticket, last)
