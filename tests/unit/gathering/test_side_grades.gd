extends NetTest
## Side-grade gear: every variant gains something and gives something up, the host enforces both, and the
## item card says so.

const KEY := "local:host"
const CLIENT := "local:client"
const VARIANTS := {
	"light_pick": "pickaxe", "heavy_pick": "pickaxe", "harvest_sickle": "survival_knife",
	"wide_scanner": "scanner", "long_scanner": "scanner", "rebreather_tank": "o2_tank", "twin_tank": "o2_tank",
	"scute_harness": "",
}


func _node_of(g: GatherService, def_id: String) -> int:
	for id: int in g.get_node_ids():
		if g.get_node_def(id).id == def_id:
			return id
	return 0


func _wear(s: Session, key: String, slot: String, item_id: String) -> void:
	var equip := s.world.inventory.get_inventory(InventoryService.equip_inv_id(key))
	equip.set_slot(InventoryService.EQUIP_SLOTS.find(slot), item_id, 1 if item_id != "" else 0)
	s.world.inventory.server_changed(equip.inventory_id)


func _hold(s: Session, item_id: String) -> void:
	s.world.players.get_local_player().set("held_item_id", item_id)


func test_every_variant_shows_a_gain_and_a_cost() -> void:
	for id: String in VARIANTS:
		var def := Content.get_item(id)
		assert_not_null(def, id)
		if def == null:
			continue
		assert_eq(def.variant_of, str(VARIANTS[id]), id)
		var gains := 0
		var costs := 0
		var first_cost := -1
		var rows := GearTradeoffs.lines(def)
		for i in rows.size():
			if bool(rows[i]["gain"]):
				gains += 1
				assert_eq(first_cost, -1, "%s lists gains first" % id)
			else:
				costs += 1
				first_cost = i
		assert_gt(gains, 0, "%s gains something" % id)
		assert_gt(costs, 0, "%s costs something" % id)
		assert_true(ResourceLoader.exists(def.icon_path), "%s has its own icon" % id)
		assert_true(ResourceLoader.exists("res://assets/models/items/%s.glb" % id), "%s has a model" % id)
		assert_not_null(Content.get_recipe(id), "%s can be made" % id)
	assert_true(GearTradeoffs.lines(Content.get_item("pickaxe")).is_empty(), "ordinary gear has no list")
	assert_true(GearTradeoffs.lines(Content.get_item("hicap_o2_tank")).is_empty())


func test_card_lines_match_the_data() -> void:
	var texts: Array = GearTradeoffs.lines(Content.get_item("light_pick")).map(func(r: Dictionary) -> String: return str(r["text"]))
	assert_true(texts.any(func(t: String) -> bool: return t.contains("faster swings")), str(texts))
	assert_true(texts.any(func(t: String) -> bool: return t.contains("iron vein")), str(texts))
	var card := GearTradeoffs.new()
	add_child_autofree(card)
	card.show_item(Content.get_item("twin_tank"), 200.0)
	assert_true(card.visible)
	var colors := {}
	for l: Label in card.get_children().slice(1):
		colors[l.get_theme_color(&"font_color")] = true
	assert_true(colors.has(UiStyle.COLOR_GREEN) and colors.has(UiStyle.COLOR_RED), "gain and cost colours")
	card.show_item(Content.get_item("stone"), 200.0)
	assert_false(card.visible)


func test_light_pick_cannot_break_iron() -> void:
	var host := await start_host({}, KEY, true)
	var g := host.world.gathering
	host.world.inventory.server_give(KEY, "light_pick", 1)
	host.world.inventory.server_give(KEY, "pickaxe", 1)
	var player := host.world.players.get_local_player()
	var iron := _node_of(g, "iron_vein")
	player.global_position = g.get_node_position(iron) + Vector3(1.0, 0.5, 0)
	assert_eq(g.check_hit(KEY, iron, "light_pick"), "too hard")
	assert_eq(g.check_hit(KEY, iron, "pickaxe"), "")
	var prompt := (g.get_node_visual(iron).get_node("Interactable") as NodeInteractable)
	assert_true(prompt.is_refused("light_pick"))
	assert_string_contains(prompt.get_use_prompt(player, "light_pick"), "too dense")
	assert_false(prompt.is_refused("pickaxe"))
	var copper := _node_of(g, "copper_vein")
	player.global_position = g.get_node_position(copper) + Vector3(1.0, 0.5, 0)
	assert_eq(g.check_hit(KEY, copper, "light_pick"), "")


func test_yield_tools_give_more_and_the_sickle_finds_no_seeds() -> void:
	var host := await start_host({}, KEY, true)
	var g := host.world.gathering
	var inv := host.world.inventory.get_player_inventory(KEY)
	for id: String in ["heavy_pick", "harvest_sickle"]:
		inv.add(id, 1)
	var maul := Content.get_item("heavy_pick")
	var sickle := Content.get_item("harvest_sickle")
	assert_eq(g.extra_yield(sickle, Content.get_resource_node("rock")), 0, "not made for stone")
	assert_eq(g.extra_yield(maul, Content.get_resource_node("fiber_plant")), 0)
	var copper := _node_of(g, "copper_vein")
	var def := g.get_node_def(copper)
	for i in def.hits_to_break:
		if g.server_hit(KEY, copper, "heavy_pick"):
			break
	assert_eq(inv.count_of("copper_ore"), int(def.drops["copper_ore"]) + int(maul.get_stat("gather_yield")))
	var fiber := _node_of(g, "fiber_plant")
	var plant := g.get_node_def(fiber)
	var chances := plant.bonus_drops
	plant.bonus_drops = {"bulbstalk_seed": 1.0}
	for i in plant.hits_to_break:
		if g.server_hit(KEY, fiber, "harvest_sickle"):
			break
	plant.bonus_drops = chances
	assert_eq(inv.count_of("plant_fiber"), int(plant.drops["plant_fiber"]) + int(sickle.get_stat("gather_yield")))
	assert_eq(inv.count_of("bulbstalk_seed"), 0, "no seeds")


func test_host_holds_a_slow_tool_to_its_pace() -> void:
	var host := await start_host({}, KEY, true)
	var g := host.world.gathering
	var now := 100000
	var maul_swings := 0
	var pick_swings := 0
	for i in 40:                      # ten seconds of packets every 250 ms
		if g._swing_ready(KEY, "heavy_pick", now + i * 250):
			maul_swings += 1
		if g._swing_ready("other", "light_pick", now + i * 250):
			pick_swings += 1
	assert_between(maul_swings, 9, 13, "a spammed maul still swings about once a second")
	assert_lt(maul_swings, pick_swings / 2.0)


func test_tanks_trade_size_for_speed() -> void:
	var host := await start_host({}, KEY, true)
	var sv := host.world.survival
	var p := host.world.players.get_local_player()
	var plain := p.get_sprint_speed()
	_wear(host, KEY, "tank", "o2_tank")
	var ordinary := sv.get_max_oxygen(KEY)
	assert_almost_eq(p.get_sprint_speed(), plain, 0.01)
	_wear(host, KEY, "tank", "twin_tank")
	assert_gt(sv.get_max_oxygen(KEY), ordinary)
	assert_lt(p.get_sprint_speed(), plain * 0.8, "heavy bottles slow a sprint")
	assert_gte(p.get_sprint_speed(), p.walk_speed)
	_wear(host, KEY, "tank", "rebreather_tank")
	assert_lt(sv.get_max_oxygen(KEY), ordinary)
	assert_almost_eq(p.get_sprint_speed(), plain, 0.01)
	var fast := SurvivalModel.new_stats(sv.config, 100.0)
	var slow := SurvivalModel.new_stats(sv.config, 100.0)
	fast["oxygen"] = 0.0
	slow["oxygen"] = 0.0
	SurvivalModel.step(fast, 1.0, true, 100.0, sv.config, 1.0, 1.0, false, 3.0)
	SurvivalModel.step(slow, 1.0, true, 100.0, sv.config)
	assert_almost_eq(float(fast["oxygen"]), float(slow["oxygen"]) * 3.0, 0.01)


func test_scute_harness_blunts_bites_for_breath() -> void:
	var host := await start_host({}, KEY, true)
	var sv := host.world.survival
	var bare := sv.creature_damage(20.0, KEY)
	_wear(host, KEY, "layer", "scute_harness")
	assert_almost_eq(sv.creature_damage(20.0, KEY), bare * 0.6, 0.01)
	assert_almost_eq(sv.creature_damage(20.0), bare, 0.01, "only for the wearer")
	assert_almost_eq(host.world.players.get_local_player()._stamina_gear, 1.4, 0.01)


func test_scanners_trade_reach_time_and_aim() -> void:
	var host := await start_host({}, KEY, true)
	var u := host.world.unlocks
	var inv := host.world.inventory
	inv.server_give(KEY, "scanner", 1)
	inv.server_give(KEY, "long_scanner", 1)
	inv.server_give(KEY, "wide_scanner", 1)
	var def := Content.get_scannable("tank_fragment")
	_hold(host, "scanner")
	var normal := u.scan_seconds(KEY, def)
	_hold(host, "long_scanner")
	assert_gt(u.scan_seconds(KEY, def), normal * 1.5)
	var player := host.world.players.get_local_player()
	var at: Vector3 = u.scannable_instances["crash_tank_0"]["pos"]
	player.global_position = at + Vector3(u.config.scan_reach + 4.0, 0, 0)
	assert_eq(u.check_scan(KEY, "tank_fragment", "crash_tank_0"), "scan not started", "in reach, but it has to take its time")
	u.request_scan_begin("tank_fragment", "crash_tank_0")
	assert_ne(u.check_scan(KEY, "tank_fragment", "crash_tank_0"), "", "not instantly")
	(u._scan_starts[KEY] as Dictionary)["msec"] = Time.get_ticks_msec() - 60000
	assert_eq(u.check_scan(KEY, "tank_fragment", "crash_tank_0"), "")
	_hold(host, "scanner")
	assert_eq(u.check_scan(KEY, "tank_fragment", "crash_tank_0"), "too far", "the ordinary scanner can't")
	# A lost target restarts the longsight scan at once.
	_hold(host, "long_scanner")
	var ctl: ScanController = player.get_node("ScanController")
	var target := host.world.get_node("ScanProps/crash_tank_0/Scannable") as Scannable
	ctl.step(0.5, true, target)
	assert_gt(ctl.progress_s, 0.0)
	ctl.step(0.02, true, null)
	assert_eq(ctl.progress_s, 0.0)


func test_wide_scanner_finds_a_target_beside_the_crosshair() -> void:
	var host := await start_host({}, KEY, true)
	var player := host.world.players.get_local_player()
	host.world.inventory.server_give(KEY, "wide_scanner", 1)
	var body := host.world.get_node("ScanProps/crash_tank_0") as StaticBody3D
	player.set_physics_process(false)
	player.global_position = body.global_position + Vector3(0, 0.3, 3.2)
	player.rotation = Vector3.ZERO
	player.aim_ray.get_parent_node_3d().rotation = Vector3(-0.35, deg_to_rad(16.0), 0)
	player._apply_held_stats(Content.get_item("wide_scanner"))
	await wait_physics_frames(3)
	var found := player._find_in_cone()
	assert_not_null(found, "found without being aimed at")
	if found != null:
		assert_eq(found.get_parent(), body)
	player.aim_ray.get_parent_node_3d().rotation = Vector3(-0.35, deg_to_rad(120.0), 0)
	var behind := player._find_in_cone()
	assert_true(behind == null or behind.get_parent() != body, "nothing behind you")
	player.aim_ray.get_parent_node_3d().rotation = Vector3(-0.35, deg_to_rad(16.0), 0)
	host.world.unlocks.server_register_scan(KEY, "tank_fragment", "crash_tank_0")
	var after := player._find_in_cone()
	assert_true(after == null or after.get_parent() != body, "finished scans are left alone")


func test_client_side_grades_are_enforced_by_the_host() -> void:
	var host := await start_host()
	var client := await join_client(host)
	host.world.gathering.config.min_hit_interval_s = 0.0
	var inv := host.world.inventory
	inv.server_give(CLIENT, "light_pick", 1)
	inv.server_give(CLIENT, "twin_tank", 1)
	assert_true(await eventually(func() -> bool:
		return client.world.inventory.get_local_inventory().count_of("twin_tank") == 1))
	var slot := -1
	var mine := client.world.inventory.get_local_inventory()
	for i in mine.slots.size():
		if not mine.slots[i].is_empty() and str(mine.slots[i]["id"]) == "twin_tank":
			slot = i
	client.world.inventory.request_equip(slot)
	var full := float(Content.get_item("twin_tank").get_stat("o2_capacity"))
	assert_true(await eventually(func() -> bool: return host.world.survival.get_max_oxygen(CLIENT) >= full), "host sees the tank")
	var p := client.world.players.get_local_player()
	assert_true(await eventually(func() -> bool: return p.get_sprint_speed() < p.sprint_speed * 0.8), "client runs slower")
	var g := host.world.gathering
	var iron := _node_of(g, "iron_vein")
	p.global_position = g.get_node_position(iron) + Vector3(1.0, 0.5, 0)
	await eventually(func() -> bool:
		return host.world.players.get_player_by_key(CLIENT).global_position.distance_to(g.get_node_position(iron)) < 4.0)
	for i in 8:
		client.world.gathering.request_hit(iron, "light_pick")
		await wait_physics_frames(2)
	assert_true(g.is_node_alive(iron), "the chipper never opens an iron seam")
	assert_eq(inv.get_player_inventory(CLIENT).count_of("iron_ore"), 0)
	var copper := _node_of(g, "copper_vein")
	p.global_position = g.get_node_position(copper) + Vector3(1.0, 0.5, 0)
	await eventually(func() -> bool:
		return host.world.players.get_player_by_key(CLIENT).global_position.distance_to(g.get_node_position(copper)) < 4.0)
	for i in 5:
		client.world.gathering.request_hit(copper, "light_pick")
		await wait_physics_frames(2)
	assert_true(await eventually(func() -> bool: return inv.get_player_inventory(CLIENT).count_of("copper_ore") > 0))
