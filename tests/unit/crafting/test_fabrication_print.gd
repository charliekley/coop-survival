extends NetTest
## Fabrication prints: a station crafting shows a print job on every peer; the item arrives at the end.

const KEY := "local:host"
const CLIENT_KEY := "local:client"
const RECIPE := "o2_tank"


func _station(host: Session, key: String) -> int:
	var w := host.world
	w.unlocks.server_unlock(key, "bp_o2_tank")
	w.inventory.server_give(key, "metal_plate", 6)
	w.inventory.server_give(key, "resin", 6)
	var base := w.environment.get_spawn_point() + Vector3(12, 0, 12)
	base.y = w.get_height(base.x, base.z)
	var fab := w.building.server_place("fabricator", Transform3D(Basis(), base), key)
	await wait_physics_frames(3)
	return fab


func test_print_job_has_recipe_duration_and_delivers_at_the_end() -> void:
	var host := await start_host({}, KEY, true)
	var c := host.world.crafting
	var fab := await _station(host, KEY)
	assert_gt(fab, 0)
	var recipe := Content.get_recipe(RECIPE)
	assert_eq(c.server_enqueue(KEY, RECIPE, "fabricator", fab), "")
	await wait_physics_frames(2)
	assert_true(c.prints.has(fab), "print job created")
	assert_eq(str(c.prints[fab]["recipe"]), RECIPE)
	assert_almost_eq(float(c.prints[fab]["duration"]), recipe.craft_time, 0.001)
	var inv := host.world.inventory.get_player_inventory(KEY)
	assert_eq(inv.count_of(RECIPE), 0, "not delivered before the end")
	var p := c.get_print_progress(fab)
	assert_true(p >= 0.0 and p < 1.0)
	assert_true(await eventually(func() -> bool: return inv.count_of(RECIPE) == 1, recipe.craft_time + 4.0), "delivered")
	assert_false(c.prints.has(fab), "print cleared after delivery")
	assert_almost_eq(c.get_print_progress(fab), -1.0, 0.001)


func test_queue_prints_one_after_another() -> void:
	var host := await start_host({}, KEY, true)
	var c := host.world.crafting
	var fab := await _station(host, KEY)
	var started: Array[String] = []
	c.print_started.connect(func(_s: int, r: String) -> void: started.append(r))
	assert_eq(c.server_enqueue(KEY, RECIPE, "fabricator", fab), "")
	assert_eq(c.server_enqueue(KEY, "o2_tank", "fabricator", fab), "")
	await wait_physics_frames(2)
	assert_eq(started.size(), 1, "only the head job prints")
	assert_eq(c.get_queue(KEY).size(), 2)
	var inv := host.world.inventory.get_player_inventory(KEY)
	var total := Content.get_recipe(RECIPE).craft_time * 2.0
	assert_true(await eventually(func() -> bool: return inv.count_of(RECIPE) == 2, total + 5.0))
	assert_eq(started.size(), 2, "second printed after the first")


func test_insufficient_materials_creates_no_print() -> void:
	var host := await start_host({}, KEY, true)
	var c := host.world.crafting
	var fab := await _station(host, KEY)
	host.world.inventory.get_player_inventory(KEY).remove("resin", 6)
	assert_eq(c.server_enqueue(KEY, RECIPE, "fabricator", fab), "Missing materials")
	await wait_physics_frames(2)
	assert_true(c.prints.is_empty())


func test_client_sees_print_and_late_joiner_sees_it_in_progress() -> void:
	var host := await start_host()
	var client := await join_client(host, CLIENT_KEY)
	var fab := await _station(host, CLIENT_KEY)
	var base: Vector3 = host.world.building.get_piece_node(fab).global_position
	client.world.players.get_local_player().teleport(base + Vector3(0, 1, 2))
	await eventually(func() -> bool:
		var pl := host.world.players.get_player_by_key(CLIENT_KEY)
		return pl != null and pl.global_position.distance_to(base) < 4.0)
	client.world.crafting.request_craft(RECIPE, fab)
	assert_true(await eventually(func() -> bool: return host.world.crafting.prints.has(fab)), "host print")
	assert_true(await eventually(func() -> bool: return client.world.crafting.prints.has(fab)), "client print")
	var late := await join_client(host, "local:late")
	assert_true(await eventually(func() -> bool: return late.world.crafting.prints.has(fab)), "late joiner sees it")
	assert_gt(late.world.crafting.get_print_progress(fab), -0.5)
	assert_eq(client.world.inventory.get_local_inventory().count_of(RECIPE), 0, "not yet")
	var recipe := Content.get_recipe(RECIPE)
	assert_true(await eventually(func() -> bool:
		return client.world.inventory.get_local_inventory().count_of(RECIPE) == 1, recipe.craft_time + 5.0), "item arrives")
	assert_true(await eventually(func() -> bool: return not late.world.crafting.prints.has(fab)), "print ends everywhere")
