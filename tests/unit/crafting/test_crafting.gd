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
