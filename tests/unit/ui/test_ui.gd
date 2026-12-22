extends NetTest
## UI smoke tests: menu, HUD bound to a solo session, every screen opens/closes with the input
## lock toggling, hotbar reacts to inventory changes, icon generator, settings.

const MAIN_MENU := preload("res://ui/main_menu.tscn")
const GAME_UI := preload("res://ui/game_ui.tscn")
const ALL_SCREENS: Array[String] = ["inventory", "crafting", "build_menu", "research", "log", "container", "machine", "pause", "map"]


func _make_ui() -> Array:
	var host := await start_host({}, "local:host", true)
	var ui := GAME_UI.instantiate() as GameUI
	get_tree().root.add_child(ui)
	ui.bind_session(host)
	await wait_physics_frames(3)
	return [host, ui]


func after_each() -> void:
	for n: Node in get_tree().root.get_children():
		if n is GameUI or n is MainMenu:
			n.queue_free()
	await super.after_each()


func test_main_menu_builds_and_shows_message() -> void:
	var menu := MAIN_MENU.instantiate() as MainMenu
	get_tree().root.add_child(menu)
	await wait_physics_frames(2)
	assert_eq(menu.get_page(), MainMenu.Page.MAIN)
	menu.show_message("Could not join: nope")
	assert_eq(menu.get_message_text(), "Could not join: nope")
	assert_ne(menu.get_steam_status_text(), "")
	menu.show_page(MainMenu.Page.CONTROLS)
	assert_true(menu.is_page_visible(), "Controls page from the main menu")
	assert_gt(menu.find_children("*", "ControlsList", true, false).size(), 0)
	menu.queue_free()


func test_menu_offers_dev_mode_in_debug_builds() -> void:
	var menu := MAIN_MENU.instantiate() as MainMenu
	get_tree().root.add_child(menu)
	await wait_physics_frames(1)
	var found := menu.find_child("DevModeButton", true, false) != null
	assert_eq(found, App.dev_mode_available(), "Dev Mode button only where dev mode is allowed")
	assert_eq(App.cheats_enabled(), App.has_arg("cheats"), "cheats stay off outside dev mode")
	menu.queue_free()


func test_menu_background_art_day_and_night() -> void:
	assert_true(MenuBackground.is_night_hour(22))
	assert_true(MenuBackground.is_night_hour(3))
	assert_false(MenuBackground.is_night_hour(12))
	var holder := Control.new()
	holder.size = Vector2(1280, 720)
	add_child_autofree(holder)
	var bg := MenuBackground.new()
	holder.add_child(bg)
	await wait_process_frames(1)
	assert_eq(bg.size, holder.size, "fills its parent")
	bg.set_night(false)
	assert_true(bg.has_art(), "day key art loads")
	assert_false(bg.is_night())
	var rect := bg.get_art_rect()
	assert_true(rect.encloses(Rect2(Vector2.ZERO, bg.size)), "art always covers the screen")
	bg.set_night(true)
	assert_true(bg.has_art(), "night key art loads")
	assert_true(bg.is_night())


func test_world_select_lists_and_creates() -> void:
	var panel := WorldSelectPanel.new()
	panel.save_root = save_root
	get_tree().root.add_child(panel)
	await wait_physics_frames(1)
	var chosen: Array[Dictionary] = []
	panel.world_chosen.connect(func(o: Dictionary) -> void: chosen.append(o))
	panel._name_edit.text = "alpha"
	panel._seed_edit.text = "42"
	panel._on_create()
	assert_eq(chosen.size(), 1)
	assert_eq(chosen[0]["world_name"], "alpha")
	assert_eq(chosen[0]["seed"], 42)
	assert_true(chosen[0]["new"])
	assert_eq(chosen[0]["difficulty"], "normal", "Normal by default")
	panel.set_difficulty("relaxed")
	panel._name_edit.text = "beta"
	panel._on_create()
	assert_eq(chosen[1]["difficulty"], "relaxed")
	panel.queue_free()


func test_screens_open_close_toggle_input_lock() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	var player := host.world.get_local_player()
	assert_not_null(player, "local player exists")
	for id: String in ALL_SCREENS:
		ui.open_screen(id, {"entity_id": 0, "inventory_id": "nope", "station": "hand", "log_id": ""})
		await wait_physics_frames(1)
		assert_not_null(ui.get_screen(id), id)
		assert_eq(ui.get_current_screen(), ui.get_screen(id), "%s open" % id)
		assert_true(player.input_locked, "%s locks input" % id)
		ui.close_screen()
		assert_false(player.input_locked, "%s unlocks input" % id)
		assert_null(ui.get_current_screen())


func test_screens_are_mutually_exclusive() -> void:
	var r := await _make_ui()
	var ui: GameUI = r[1]
	ui.open_screen("inventory")
	ui.open_screen("research")
	assert_false(ui.get_screen("inventory").visible)
	assert_true(ui.get_screen("research").visible)
	ui.toggle_screen("research")
	assert_false(ui.is_screen_open())


func test_ui_requested_opens_screens_and_toasts() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	host.world.request_ui("build_menu")
	assert_eq(ui.get_current_screen().screen_id, "build_menu")
	host.world.request_ui("message", {"text": "hello there"})
	assert_true("hello there" in ui.get_toasts().get_texts())
	host.world.request_ui("crafting", {"station": "fabricator", "entity_id": 5})
	assert_eq(ui.get_current_screen().screen_id, "crafting")


func test_build_menu_cards_explain_pieces() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	host.world.inventory.get_player_inventory(host.local_player_key()).clear()
	host.world.request_ui("build_menu")
	var tips: Array[String] = []
	for n: Node in ui.get_current_screen().find_children("*", "PanelContainer", true, false):
		tips.append((n as Control).tooltip_text)
	assert_true(Content.get_build_piece("battery").description in tips, "hovering a card shows what it does")
	var accent := 0
	for n: Node in ui.get_current_screen().find_children("BuildButton", "Button", true, false):
		if (n as Button).theme_type_variation == &"AccentButton":
			accent += 1
	assert_eq(accent, 0, "with an empty backpack nothing looks ready to build")


func test_machine_panel_says_what_the_machine_does() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	var key := host.local_player_key()
	var pos := host.world.environment.get_spawn_point() + Vector3(6, 0, 6)
	var id := host.world.building.server_place("battery", Transform3D(Basis(), pos), key)
	assert_gt(id, 0)
	host.world.request_ui("machine", {"entity_id": id})
	var texts: Array[String] = []
	for n: Node in ui.get_current_screen().find_children("*", "Label", true, false):
		texts.append((n as Label).text)
	assert_true(Content.get_build_piece("battery").description in texts)
	assert_false(_visible_label(ui, "Input"), "a battery has no input buffer to show")
	assert_false(_visible_label(ui, "Output"))


func _visible_label(ui: GameUI, text: String) -> bool:
	for n: Node in ui.get_current_screen().find_children("*", "Label", true, false):
		if (n as Label).text == text and (n as Label).is_visible_in_tree():
			return true
	return false


func test_teammate_death_toast() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	host.world.survival.anyone_died.emit("local:someone_else", "suffocation")
	var found := false
	for t: String in ui.get_toasts().get_texts():
		found = found or ("died (out of oxygen)" in t and "backpack" in t)
	assert_true(found, "teammate death is announced with the reason")
	var before := ui.get_toasts().get_texts().size()
	host.world.survival.anyone_died.emit(host.local_player_key(), "suffocation")
	assert_eq(ui.get_toasts().get_texts().size(), before, "your own death uses the death screen, not a toast")


func test_hotbar_shows_item_after_give() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	var key := host.local_player_key()
	var item_id := "pickaxe"  # tools go to the hotbar; materials fill the backpack first
	host.world.inventory.get_player_inventory(key).clear()
	var left := host.world.inventory.server_give(key, item_id, 1)
	assert_eq(left, 0)
	await wait_physics_frames(2)
	var found := false
	for v: InventorySlotView in ui.get_hud().get_hotbar().get_views():
		if v.current_stack().get("id", "") == item_id:
			found = true
	assert_true(found, "hotbar shows the given item")


func test_inventory_grid_has_32_slots() -> void:
	var r := await _make_ui()
	var ui: GameUI = r[1]
	ui.open_screen("inventory")
	var screen := ui.get_screen("inventory") as InventoryScreen
	assert_eq(screen._grid.get_slot_views().size(), InventoryService.PLAYER_SLOTS)
	assert_eq(screen._equip_grid.get_slot_views().size(), InventoryService.EQUIP_SLOTS.size())


func test_pause_screen_and_toast_on_missing_services() -> void:
	var r := await _make_ui()
	var ui: GameUI = r[1]
	ui.open_screen("pause")
	assert_true(ui.get_screen("pause").visible)
	ui.get_screen("pause")._on_save()
	assert_true("World saved" in ui.get_toasts().get_texts())


func test_stats_hud_and_death_overlay() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	var key := host.local_player_key()
	var stats := {"health": 50.0, "max_health": 100.0, "oxygen": 10.0, "max_oxygen": 100.0, "hunger": 80.0, "thirst": 80.0, "dead": false}
	host.world.survival.stats_changed.emit(key, stats)
	assert_almost_eq(ui.get_hud().get_stat_bar("health").get_fraction(), 0.5, 0.001)
	assert_true(ui.get_hud().get_stat_bar("oxygen").is_warning(), "oxygen below 25% warns")
	host.world.survival.stats_changed.emit(key, stats.merged({"health": 20.0}, true))
	assert_gt(ui.get_hud().get_vignette_alpha(), 0.0, "damage vignette")
	host.world.survival.stats_changed.emit(key, stats.merged({"dead": true, "cause": "suffocation"}, true))
	assert_true(ui._death.visible)
	assert_string_contains(ui._death.get_cause_text(), "oxygen", "says what killed you")
	assert_string_contains(ui._death.get_cause_text(), "Tip:")
	assert_eq(ui._death.get_respawn_text(), DeathOverlay.RESPAWN_POD, "no cot set: the pod")
	assert_true(host.world.get_local_player().input_locked)
	host.world.survival.stats_changed.emit(key, stats)
	assert_false(ui._death.visible)
	assert_false(host.world.get_local_player().input_locked)


func test_icon_generator() -> void:
	ItemIcons.clear_cache()
	var item_id: String = Content.items.keys()[0]
	var tex := ItemIcons.get_icon(item_id)
	assert_not_null(tex)
	assert_same(ItemIcons.get_icon(item_id), tex, "cached")
	assert_eq(ItemIcons.make_icon(Color.RED).get_width(), ItemIcons.ICON_SIZE, "generated fallback icon")
	for id: String in Content.items:
		var def := Content.get_item(id)
		assert_true(ResourceLoader.exists(def.icon_path), "%s has a picture" % id)
		assert_false(ItemIcons.needs_initials(id), "%s needs no initials" % id)
		assert_ne(def.usage, "", "%s says how to use it" % id)
	assert_not_null(ItemIcons.get_icon("totally_unknown_item"))
	assert_eq(ItemIcons.initials_of("Copper Ingot"), "CI")
	assert_eq(ItemIcons.initials_of("stone"), "St")
	var img := ItemIcons.make_icon(Color.RED).get_image()
	assert_eq(img.get_pixel(0, 0).a, 0.0, "corner transparent")
	assert_gt(img.get_pixel(32, 32).a, 0.99, "centre opaque")


func test_inventory_actions_find_target_slot() -> void:
	var inv := Inventory.new("t", 4)
	inv.set_slot(0, "stone", 3)
	assert_eq(InventoryActions.find_target_slot(inv, "stone", Vector2i(0, 4), false, -1), 0, "stack onto same item")
	assert_eq(InventoryActions.find_target_slot(inv, "resin", Vector2i(0, 4), false, -1), 1, "first empty")
	assert_eq(InventoryActions.find_target_slot(inv, "resin", Vector2i(0, 1), false, -1), -1, "range full")


func test_settings_panel_writes_settings() -> void:
	var panel := SettingsPanel.new()
	get_tree().root.add_child(panel)
	await wait_physics_frames(1)
	var old: Variant = Settings.get_value("fov")
	panel.get_slider("fov").value = 95.0
	assert_eq(float(Settings.get_value("fov")), 95.0)
	Settings.set_value("fov", old)
	panel.queue_free()


func test_stamina_bar_shows_only_while_draining() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	var p := host.world.get_local_player()
	p.stamina = p.stamina_max
	await wait_process_frames(2)
	assert_false(ui.get_hud().get_stamina_bar().visible, "hidden when full")
	p.set_physics_process(false)  # keep regen from refilling it during the check
	p.stamina = p.stamina_max * 0.4
	await wait_process_frames(2)
	assert_true(ui.get_hud().get_stamina_bar().visible, "shown while not full")
	assert_almost_eq(ui.get_hud().get_stamina_bar().get_fraction(), 0.4, 0.01)


func test_compass_bearings() -> void:
	# Facing north (-Z, yaw 0): a target to the east (+X) is 90 degrees to the right (negative).
	assert_almost_eq(Compass.relative_bearing(0.0, Vector3.ZERO, Vector3(10, 0, 0)), -PI * 0.5, 0.001)
	assert_almost_eq(Compass.relative_bearing(0.0, Vector3.ZERO, Vector3(0, 0, -10)), 0.0, 0.001)
	# Turned left 90 degrees (facing west): the west target is straight ahead.
	assert_almost_eq(Compass.relative_bearing(PI * 0.5, Vector3.ZERO, Vector3(-10, 0, 0)), 0.0, 0.001)
	assert_almost_eq(Compass.bearing_to_x(0.0, 500.0), 250.0, 0.001)
	assert_lt(Compass.bearing_to_x(0.5, 500.0), 250.0, "left of centre for targets on the left")
	assert_true(is_nan(Compass.bearing_to_x(PI, 500.0)), "behind you is off the strip")
	var r := await _make_ui()
	var ui: GameUI = r[1]
	assert_not_null(ui.get_hud().get_compass().player, "compass follows the local player")


func test_objectives_data_is_valid() -> void:
	var list := ObjectiveList.load_default()
	assert_gt(list.objectives.size(), 5)
	for o: ObjectiveDef in list.objectives:
		assert_ne(o.text, "", "objective has text")
		match o.kind:
			"item":
				assert_true(Content.has_item(o.target), "item %s" % o.target)
			"blueprint":
				assert_not_null(Content.get_blueprint(o.target), "blueprint %s" % o.target)
			"piece":
				assert_not_null(Content.get_build_piece(o.target), "piece %s" % o.target)
			"log":
				assert_true(Content.has_log(o.target), "log %s" % o.target)
			_:
				fail_test("unknown objective kind %s" % o.kind)
		if o.poi != "":
			assert_true(o.poi in ["crash_site", "pod", "grove", "ore_field", "cave", "artifact", "aft_section"], "poi %s exists" % o.poi)


func test_objective_panel_follows_progress() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	var key := "local:host"
	var panel := ui.get_hud().get_objective_panel()
	var list := panel.list
	assert_eq(panel.refresh(host.world, key), 0, "fresh player starts at the first objective")
	assert_eq(panel.get_text(), list.objectives[0].text)
	host.world.inventory.server_give(key, "pickaxe", 1)
	assert_eq(panel.refresh(host.world, key), 1, "pickaxe done")
	# Skipping ahead counts everything before as done.
	host.world.unlocks.server_unlock(key, "bp_power")
	var power_idx := -1
	for i in list.objectives.size():
		if list.objectives[i].target == "bp_power":
			power_idx = i
	assert_eq(panel.refresh(host.world, key), power_idx + 1)
	assert_true(panel.visible)


func test_map_bakes_and_projects_north_up() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	ui.open_screen("map")
	assert_false((ui.get_screen("map") as MapScreen).get_map().is_baked())
	ui.close_screen()
	host.world.unlocks.server_unlock(host.local_player_key(), "bp_fabricator")
	ui.open_screen("map")
	await wait_process_frames(2)
	var screen := ui.get_screen("map") as MapScreen
	var map := screen.get_map()
	assert_true(map.is_baked(), "terrain baked on open")
	assert_lt(map.view_span, map.max_span(), "opens around the player")
	map.reset_view()
	var s := map.size
	var half := map.max_span() * 0.5
	assert_eq(map.world_to_map(Vector3.ZERO), s * 0.5, "origin in the middle")
	assert_eq(map.world_to_map(Vector3(0, 0, -half)), Vector2(s.x * 0.5, 0), "north (-Z) at the top")
	assert_eq(map.world_to_map(Vector3(half, 0, 0)), Vector2(s.x, s.y * 0.5), "east at the right")
	var target := Vector3(60, 0, -40)
	var at := map.world_to_map(target)
	map.zoom(0.5, at)
	assert_almost_eq(map.view_span, map.max_span() * 0.5, 0.01, "zoomed in")
	assert_true(map.world_to_map(target).is_equal_approx(at), "point under cursor stays put")
	map.toggle_waypoint(at)
	assert_true(ui.get_hud().get_compass().waypoint.is_finite())
	ui.close_screen()
	ui.open_screen("map")
	assert_eq(ui.get_hud().get_compass().waypoint, map.waypoint)
	map.toggle_waypoint(map.world_to_map(map.waypoint))
	assert_eq(ui.get_hud().get_compass().waypoint, Vector3.INF)


func test_compass_points_at_the_current_objective() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	var key := "local:host"
	var hud := ui.get_hud()
	# The pod directive chain points the compass first; finish it so the objective card leads.
	var directives := host.world.story.directives
	for d: DirectiveDef in directives.chain:
		directives.server_complete(key, d.id)
	host.world.unlocks.server_unlock(key, "bp_automation")
	hud._poll()
	var obj := hud.get_objective_panel().get_current()
	assert_eq(obj.target, "auto_extractor")
	assert_eq(hud.get_compass().objective_poi, "ore_field")
	assert_eq(hud.get_compass().objective_label, "Ore field")
	assert_true(host.world.environment.get_poi_names().has("ore_field"))
	ui.open_screen("map")
	await wait_process_frames(2)
	assert_eq((ui.get_screen("map") as MapScreen).get_map().objective_poi, "ore_field", "map rings it too")


func test_bulk_craft_counts_what_you_can_afford() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var key := "local:host"
	var inv := host.world.inventory.get_player_inventory(key)
	inv.clear()
	host.world.inventory.server_give(key, "plant_fiber", 7)
	var panel := CraftingPanel.new()
	add_child_autofree(panel)
	panel.setup(host.world, "hand", 0)
	var need := int(Content.get_recipe("rope").inputs["plant_fiber"])
	assert_eq(panel.affordable_count("rope", CraftingPanel.BULK_COUNT), 7 / need)
	assert_eq(panel.affordable_count("rope", 1), 1, "single click is always 1")
	inv.clear()
	assert_eq(panel.affordable_count("rope", CraftingPanel.BULK_COUNT), 1, "nothing affordable: 1, so the failure is reported")


func test_station_panel_counts_nearby_crates() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var key := host.local_player_key()
	host.world.inventory.get_player_inventory(key).clear()
	var panel := CraftingPanel.new()
	add_child_autofree(panel)
	panel.setup(host.world, "fabricator", 0)
	host.world.crafting.station_stock = {"entity_id": 77, "counts": {"metal_plate": 4}, "crates": 2}
	panel.set_station("fabricator", 77)
	assert_eq(panel.have_count("metal_plate"), 4, "crate stock counts as available")
	assert_string_contains(panel._title.text, "2 nearby crates")
	panel.set_station("hand", 0)
	assert_eq(panel.have_count("metal_plate"), 0, "hand crafting uses only the backpack")


func test_build_menu_sections_are_ordered() -> void:
	var cats: Array = ["machine", "zzz", "automation", "power", "structure", "processing", "utility", "storage", "life_support"]
	cats.sort_custom(BuildMenuScreen.category_before)
	assert_eq(cats, ["structure", "storage", "power", "processing", "life_support", "automation", "utility", "machine", "zzz"])
	for id: String in Content.build_pieces:
		var def := Content.build_pieces[id] as BuildPieceDef
		if not def.buildable:
			continue  # pod fixtures are not in the menu
		var c := def.build_category
		assert_true(BuildMenuScreen.CATEGORY_ORDER.has(c), "%s has a known build category (%s)" % [id, c])


func test_pause_controls_page_lists_real_bindings() -> void:
	var r := await _make_ui()
	var ui: GameUI = r[1]
	ui.open_screen("pause")
	var pause := ui.get_screen("pause") as PauseScreen
	pause.show_page("controls")
	assert_eq(pause.get_page(), "controls")
	assert_eq(ControlsList.keys_for("ping"), "T")
	assert_eq(ControlsList.keys_for("map"), "M")
	assert_eq(ControlsList.keys_for("no_such_action"), "")
	var texts: Array[String] = []
	for n: Node in pause.find_children("*", "Label", true, false):
		texts.append((n as Label).text)
	assert_true("Ping where you're looking (co-op)" in texts)
	assert_eq(ControlsList.row_keys("move_forward,move_left,move_back,move_right"), "W A S D")
	for e: Array in ControlsList.ENTRIES:
		for a: String in str(e[0]).split(","):
			assert_true(InputMap.has_action(a), "controls list action %s exists" % a)
	pause.show_page("main")
	assert_eq(pause.get_page(), "main")


func test_dusk_and_night_toasts() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	host.world.time_service.dusk_warning.emit()
	host.world.time_service.phase_changed.emit(true)
	var texts := " | ".join(ui.get_toasts().get_texts())
	assert_string_contains(texts, "Dusk")
	assert_string_contains(texts, "predators are hunting")


func test_relaxed_world_shows_on_the_clock() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	await wait_process_frames(30)
	assert_false("Relaxed" in ui.get_hud().get_clock_text())
	host.world.info["difficulty"] = "relaxed"
	assert_true(await eventually(func() -> bool: return "Relaxed" in ui.get_hud().get_clock_text(), 3.0))


func test_biome_watch_confirms_changes() -> void:
	var watch := BiomeWatch.new()
	add_child_autofree(watch)
	watch_signals(watch)
	watch.observe(BiomeMap.Biome.MEADOW)
	assert_signal_not_emitted(watch, "biome_entered", "first reading is silent")
	watch.observe(BiomeMap.Biome.BADLANDS)
	watch.observe(BiomeMap.Biome.MEADOW)
	assert_signal_not_emitted(watch, "biome_entered", "a one-check blip is ignored")
	watch.observe(BiomeMap.Biome.BADLANDS)
	watch.observe(BiomeMap.Biome.BADLANDS)
	assert_signal_emitted_with_parameters(watch, "biome_entered", [BiomeMap.Biome.BADLANDS])
	assert_eq(BiomeMap.display_name(BiomeMap.Biome.BADLANDS), "Rust Badlands")


func test_hotbar_names_the_item_you_switch_to() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	var key := host.local_player_key()
	var inv := host.world.inventory.get_player_inventory(key)
	inv.clear()
	host.world.inventory.server_give(key, "pickaxe", 1)
	var slot := -1
	for i in Hotbar.SLOTS:
		if not inv.get_slot(i).is_empty():
			slot = i
	assert_gt(slot, -1, "the pickaxe lands on the hotbar")
	var hotbar := ui.get_hud().get_hotbar()
	var player := host.world.get_local_player()
	player.select_slot((slot + 1) % Hotbar.SLOTS)
	player.select_slot(slot)
	await wait_process_frames(2)
	assert_eq(hotbar.get_caption_text(), "Pickaxe", "names the tool above the bar")
	player.select_slot((slot + 1) % Hotbar.SLOTS)
	assert_eq(hotbar.get_caption_text(), Hotbar.EMPTY_CAPTION)


func test_crafting_book_shows_only_known_recipes() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	var key := host.local_player_key()
	ui.open_screen("inventory")
	var pda := ui.get_screen("inventory") as InventoryScreen
	pda.show_tab(InventoryScreen.Tab.CRAFTING)
	var book := pda.get_crafting()
	var listed := book.get_listed_recipe_ids()
	assert_true(listed.has("rope"), "standard hand recipe")
	assert_true(listed.has("smelt_iron"), "standard station recipes are in the book too")
	assert_false(listed.has("medkit"), "locked until its blueprint is found")
	assert_gt(book.get_hidden_count(), 0, "locked recipes are only counted")
	host.world.unlocks.server_unlock(key, "bp_medical")
	await wait_process_frames(2)
	book.refresh()
	assert_true(book.get_listed_recipe_ids().has("medkit"), "unlocking reveals it")
	book.select_recipe("smelt_iron")
	assert_eq(book.get_selected_recipe_id(), "smelt_iron")
	assert_false(book.can_craft_here(Content.get_recipe("smelt_iron")), "smelting happens at a smelter")
	pda.show_tab(InventoryScreen.Tab.DATABANK)
	var known := pda.get_databank().get_known_items()
	assert_true(known.has("plant_fiber") and known.has("iron_ore"))
	pda.get_databank().select_item("rope")
	assert_eq(pda.get_databank().get_selected_item_id(), "rope")


func test_pda_discoveries_list_unread_and_toast() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	var key := host.local_player_key()
	ui.open_screen("inventory")
	var pda := ui.get_screen("inventory") as InventoryScreen
	var disc := pda.get_discoveries()
	assert_true(disc.get_entries().is_empty())
	assert_eq(pda.get_tab_button(InventoryScreen.Tab.DISCOVERIES).text, "Discoveries")
	host.world.unlocks.server_register_scan(key, "landmark_monolith", "landmark_monolith")
	host.world.unlocks.server_register_scan(key, "landmark_fossil", "landmark_fossil")
	await wait_process_frames(2)
	assert_true("Survey  /  Black Monolith" in ui.get_toasts().get_texts())
	assert_eq(disc.get_entries().size(), 2)
	assert_eq(disc.get_unread_count(), 2)
	assert_eq(pda.get_tab_button(InventoryScreen.Tab.DISCOVERIES).text, "Discoveries (2 new)")
	pda.show_tab(InventoryScreen.Tab.DISCOVERIES)
	await wait_process_frames(2)
	assert_eq(disc.get_selected_id(), "survey_monolith", "opens the first unread entry")
	assert_eq(disc.get_unread_count(), 1, "and marks it read")
	disc.select_entry("survey_fossil")
	await wait_process_frames(2)
	assert_eq(disc.get_unread_count(), 0)
	assert_eq(pda.get_tab_button(InventoryScreen.Tab.DISCOVERIES).text, "Discoveries")


func test_navigation_and_recipe_trail() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	var w := host.world
	var key := host.local_player_key()
	assert_false(w.story.compass_online(key))
	w.inventory.server_give(key, "scrap_metal", 2)
	w.inventory.server_give(key, "plant_fiber", 1)
	w.crafting.server_craft(key, "scanner", "pod_fabricator")
	ui.get_hud()._poll()
	assert_true(ui.get_hud().get_compass().visible)
	assert_false(w.story.map_online(key))
	w.unlocks.server_unlock(key, "bp_fabricator")
	ui.open_screen("map")
	var map := (ui.get_screen("map") as MapScreen).get_map()
	assert_true(map.coverage > 0.0 and map.coverage < 10.0)
	var old := map.coverage
	w.story.survey_position(key, Vector3(-225, 5, -225))
	map.refresh_chart()
	assert_gt(map.coverage, old)
	ui.open_screen("inventory")
	var book := (ui.get_screen("inventory") as InventoryScreen).get_crafting()
	book.select_recipe("pickaxe")
	book._follow("rope")
	assert_eq(book.get_selected_recipe_id(), "rope")
	assert_true(book._tiles.has("rope"))
	assert_false(book._tiles.has("pickaxe"))
	book._back()
	assert_eq(book.get_selected_recipe_id(), "pickaxe")
	ui.open_screen("build_menu")
	var build := ui.get_screen("build_menu") as BuildMenuScreen
	for id: String in Content.build_pieces:
		if Content.get_build_piece(id).buildable:
			assert_true(BuildMenuScreen.PORTRAITS.CELLS.has(id))
	build._select("power")
	build._inspect("solar_panel")
	assert_eq(build._chosen, "solar_panel")
	ui.close_screen()


func test_relay_pins_surveyed_ore() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	var w := host.world
	var key := host.local_player_key()
	w.power.auto_tick = false
	w.time_service.paused = true
	w.time_service.set_time(0.5)
	w.unlocks.server_unlock(key, "bp_fabricator")
	for id in w.gathering.get_node_ids():
		if w.gathering.get_node_def(id).id != "iron_vein":
			continue
		var at := w.gathering.get_node_position(id)
		w.story.survey_position(key, at)
		PowerTestHelper.spawn(w, "ore_relay", at)
		PowerTestHelper.spawn(w, "solar_panel", at + Vector3.RIGHT * 4.0)
		PowerTestHelper.advance(w, 1.0)
		ui.open_screen("map")
		var screen := ui.get_screen("map") as MapScreen
		assert_gt(screen._minerals.item_count, 1)
		screen._pin_mineral(1)
		assert_true(ui.get_hud().get_compass().waypoint.is_finite())
		ui.close_screen()
		return
	fail_test("Seed has no iron")


func test_recipe_filters_refunds_and_full_pack() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var w := host.world
	var key := host.local_player_key()
	var panel := CraftingPanel.new()
	add_child_autofree(panel)
	panel.setup(w)
	panel._search.text = "roPE"
	panel._filter_changed()
	assert_true(panel._tiles.has("rope"))
	assert_eq(panel._filtered().size(), 1)
	Settings.set_value("favorite_recipes", [])
	panel._toggle_favorite("rope")
	panel._search.clear()
	panel._starred.button_pressed = true
	panel._filter_changed()
	assert_eq(panel.get_selected_recipe_id(), "rope")
	panel._toggle_favorite("rope")
	assert_true(panel._tiles.is_empty())
	var inv := w.inventory.get_player_inventory(key)
	inv.clear()
	w.inventory.server_give(key, "plant_fiber", 2)
	assert_eq(w.crafting.server_enqueue(key, "rope", "hand"), "")
	inv.add("scrap_metal", 100000)
	w.crafting._physics_process(100.0)
	panel._update_queue_bar()
	panel._list_jobs()
	assert_string_contains(panel._queue_label.text, "Backpack full")
	assert_eq(panel._cancel.get_popup().item_count, 1)
	var ticket := panel._cancel.get_popup().get_item_id(0)
	assert_false(w.crafting.server_cancel(key, ticket))
	inv.clear()
	assert_true(w.crafting.server_cancel(key, ticket))
	assert_eq(inv.count_of("plant_fiber"), 2)


func test_failed_save_does_not_report_success_or_exit() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	ui.open_screen("pause")
	var panel := ui.get_screen("pause") as PauseScreen
	var notices: Array[String] = []
	panel.toast.connect(func(t: String) -> void: notices.append(t))
	var service := host.world.save_service
	var path := service.save_path()
	assert_eq(service.save_now(), OK)
	var prior := FileAccess.get_file_as_string(path)
	# A directory at the staging path deterministically prevents a file write.
	assert_eq(DirAccess.make_dir_recursive_absolute(path + ".tmp"), OK)
	panel._on_save()
	assert_push_error("save failed")
	assert_ne(service.last_save_error, OK)
	assert_false(notices.has("World saved"))
	assert_false(panel._save_before_exit())
	assert_push_error("save failed")
	assert_true(host.world.is_configured())
	assert_eq(FileAccess.get_file_as_string(path), prior)
	DirAccess.remove_absolute(path + ".tmp")
	panel._on_save()
	assert_true(notices.has("World saved"))


func test_early_recovery_and_recipe_tracking() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	var w := host.world
	var key := host.local_player_key()
	var hud := ui.get_hud()
	var inv := w.inventory.get_player_inventory(key)
	inv.clear()
	inv.add("stone", 1)
	var p := w.get_local_player()
	w.survival._drop_backpack(key, p.global_position + Vector3.FORWARD * 8.0)
	w.crafting.pinned_recipe = "rope"
	hud._poll()
	assert_false(hud.get_compass().visible)
	assert_true(hud._recovery.visible)
	assert_string_contains(hud._recovery.text, "8 m")
	assert_string_contains(hud._tracked.text, "0 / 2")
	inv.add("plant_fiber", 2)
	hud._poll()
	assert_string_contains(hud._tracked.text, "Materials ready")
	w.unlocks.server_unlock(key,"bp_fabricator")
	hud._poll()
	assert_false(hud._recovery.visible)


func test_research_tree_covers_all_live_recipes_and_buildable_pieces_once() -> void:
	var pair := await _make_ui()
	var ui := pair[1] as GameUI
	ui.open_screen("research")
	var screen := ui.get_screen("research") as ResearchScreen
	var seen := {}
	for bp: BlueprintDef in Content.blueprints.values():
		var outputs := screen.outputs_for(bp)
		assert_false(outputs.is_empty(),bp.id)
		for start in range(0,outputs.size(),ResearchScreen.PAGE):
			screen._go(bp.id,start)
			assert_lte(screen._results.get_child_count(),ResearchScreen.PAGE+1)
		for result: Resource in outputs:
			assert_false(seen.has(result),result.resource_path)
			seen[result] = true
	for recipe: RecipeDef in Content.recipes.values():
		assert_true(seen.has(recipe),recipe.id)
	for piece: BuildPieceDef in Content.build_pieces.values():
		assert_eq(seen.has(piece),piece.buildable,piece.id)
	screen._go("bp_power")
	assert_true(screen.outputs_for(Content.get_blueprint("bp_power")).has(Content.get_build_piece("research_terminal")))
	assert_null(screen._terminal())
	assert_eq(screen._route(Content.get_build_piece("research_terminal")),"bp_automation")
	assert_eq(screen._route(Content.get_recipe("lumen_resin")),"bp_fabricator")
	assert_eq(PdaCatalog.station_name("fabricator"),Content.get_machine("fabricator").display_name)
	ui.close_screen()


func test_chart_slices_resume_in_solo_and_only_shade_revealed_ground() -> void:
	var pair := await _make_ui()
	var host := pair[0] as Session
	var ui := pair[1] as GameUI
	var key := host.local_player_key()
	host.world.unlocks.server_unlock(key,"bp_fabricator")
	ui.open_screen("map")
	var screen := ui.get_screen("map") as MapScreen
	var chart := screen.get_map()
	assert_true(chart.is_painting())
	assert_true(get_tree().paused)
	ui.close_screen()
	var cursor := chart._cursor
	await wait_process_frames(3)
	assert_eq(chart._cursor,cursor)
	ui.open_screen("map")
	for i in 120:
		if not chart.is_painting():
			break
		await get_tree().process_frame
	assert_false(chart.is_painting())
	assert_gt(chart.coverage,0.0)
	assert_lt(chart.painted_pixels,WorldMap.RESOLUTION*WorldMap.RESOLUTION/4)
	var pixels := chart.painted_pixels
	chart.refresh_chart()
	assert_false(chart.is_painting())
	assert_eq(chart.painted_pixels,pixels)
	screen._pin_home()
	assert_eq(chart.waypoint,host.world.environment.get_poi("pod"))
	screen._clear_pin()
	assert_eq(chart.waypoint,Vector3.INF)
	assert_eq(MapScreen.bearing(Vector3.FORWARD),0)
	assert_eq(MapScreen.bearing(Vector3.RIGHT),90)
	assert_eq(MapScreen.bearing(Vector3.BACK),180)
	assert_eq(MapScreen.bearing(Vector3.LEFT),270)
	ui.close_screen()


func test_guide_hides_unobserved_species() -> void:
	var pair := await _make_ui()
	var host: Session = pair[0]
	var ui: GameUI = pair[1]
	ui.open_screen("inventory",{"tab": InventoryScreen.Tab.GUIDE})
	var pda := ui.get_screen("inventory") as InventoryScreen
	assert_true(pda._guide.known.is_empty())
	host.world.unlocks.server_register_scan("local:host","bio_drifter","wild:77")
	pda.show_tab(InventoryScreen.Tab.GUIDE)
	assert_eq(pda._guide.known,PackedStringArray(["drifter"]))
	assert_eq(pda._guide._selected,1)
	pda._guide._show_entry(7)
	assert_eq(pda._guide._selected,1)
	host.world.unlocks.server_register_scan("local:host",HorizonGiant.SCANNABLE_ID,HorizonGiant.INSTANCE_KEY)
	pda.show_tab(InventoryScreen.Tab.GUIDE)
	pda._guide._show_entry(8)
	assert_eq(pda._guide._selected,8,"the horizon giant has a page although it is no creature")
	ui.close_screen()


func test_bench_can_restore_and_equip_in_solo() -> void:
	var pair := await _make_ui()
	var host: Session = pair[0]
	var ui: GameUI = pair[1]
	var w := host.world
	w.time_service.set_time(0.5)
	var at := w.get_local_player().global_position+Vector3.RIGHT*2
	var bench := PowerTestHelper.spawn(w,"mod_bench",at)
	PowerTestHelper.spawn(w,"solar_panel",at+Vector3.RIGHT*3)
	PowerTestHelper.advance(w,0.5)
	var pack := w.inventory.get_local_inventory()
	pack.clear()
	pack.add("broken_relay",1)
	pack.add("copper_wire",1)
	bench._on_interacted(w.get_local_player())
	var menu := ui.get_current_screen() as ModScreen
	assert_not_null(menu)
	if menu == null:
		return
	assert_false(menu._action.disabled)
	menu._submit()
	assert_true(menu._action.disabled)
	assert_eq(pack.count_of("reserve_mod"),1)
	menu._select("Upgrade","lung")
	assert_true(menu._action.disabled)
	pack.add("stalker_gland",1)
	pack.add("chitin_shard",1)
	menu._refresh()
	menu._submit()
	assert_true(w.inventory.server_equip(w.local_player_key(),0))
	assert_almost_eq(w.survival.get_thin_air_resist(w.local_player_key()),0.85,0.001)
