extends NetTest
## The pod directive line on the HUD and the PDA Directives tab: follow the service, respect the
## show_hints setting, and hold the later objective card back until the chain is done.

const GAME_UI := preload("res://ui/game_ui.tscn")
const KEY := "local:host"

var _old_hints: Variant


func before_each() -> void:
	super.before_each()
	_old_hints = Settings.get_value("show_hints", true)
	Settings.set_value("show_hints", true)


func after_each() -> void:
	Settings.set_value("show_hints", _old_hints)
	for n: Node in get_tree().root.get_children():
		if n is GameUI:
			n.queue_free()
	await super.after_each()


func _make_ui() -> Array:
	var host := await start_host({}, KEY, true)
	var ui := GAME_UI.instantiate() as GameUI
	get_tree().root.add_child(ui)
	ui.bind_session(host)
	await wait_physics_frames(3)
	return [host, ui]


func test_hud_shows_the_current_directive() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	var hud := ui.get_hud()
	var panel := hud.get_directive_panel()
	var svc := host.world.story.directives
	await wait_seconds(Hud.POLL_INTERVAL * 2.0)
	assert_true(panel.visible, "directive line shown for a fresh survivor")
	assert_eq(panel.get_text(), svc.chain[0].text)
	assert_true(panel.get_title().begins_with("MERIDIAN"), "the pod computer speaks")
	assert_false(hud.get_objective_panel().visible, "objective card waits for the chain")
	svc.server_complete(KEY, "exit_pod")
	svc.server_complete(KEY, "craft_scanner")
	svc.server_complete(KEY, "scan_fabricator")
	host.world.inventory.server_give(KEY, "scrap_metal", 1)
	assert_true(panel.refresh(host.world, KEY))
	assert_eq(panel.get_text(), svc.get_def("salvage_materials").text)
	assert_true(panel.is_flashing(), "completion flashes")
	assert_eq(panel.get_title(), DirectivePanel.HEADER_DONE)
	assert_string_contains(panel.get_progress_text(), "SCRAP METAL 1/2")
	await wait_seconds(Hud.POLL_INTERVAL * 2.0)
	assert_eq(hud.get_compass().objective_poi, "crash_site", "compass points at the directive's POI")


func test_hints_setting_hides_guidance() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	var hud := ui.get_hud()
	Settings.set_value("show_hints", false)
	await wait_seconds(Hud.POLL_INTERVAL * 2.0)
	assert_false(hud.get_directive_panel().visible)
	assert_false(hud.get_objective_panel().visible)
	assert_eq(hud.get_compass().objective_poi, "")
	var svc := host.world.story.directives
	svc.server_complete(KEY, "exit_pod")
	assert_eq(svc.get_current(KEY).id, "craft_scanner", "progress still tracks with hints off")
	Settings.set_value("show_hints", true)
	await wait_seconds(Hud.POLL_INTERVAL * 2.0)
	assert_true(hud.get_directive_panel().visible)


func test_objective_card_returns_after_the_chain() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	var svc := host.world.story.directives
	for d: DirectiveDef in svc.chain:
		svc.server_complete(KEY, d.id)
	assert_true(svc.is_chain_complete(KEY))
	await wait_seconds(DirectivePanel.DONE_FLASH_S + Hud.POLL_INTERVAL * 2.0)
	assert_false(ui.get_hud().get_directive_panel().visible)
	assert_true(ui.get_hud().get_objective_panel().visible, "the field checklist takes over")


func test_pda_directives_tab() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	var svc := host.world.story.directives
	svc.server_complete(KEY, "exit_pod")
	ui.open_screen("inventory")
	var pda := ui.get_screen("inventory") as InventoryScreen
	pda.show_tab(InventoryScreen.Tab.DIRECTIVES)
	var tab := pda.get_directives()
	assert_true(tab.visible)
	assert_eq(tab.get_row_count(), svc.chain.size())
	assert_true(tab.get_row_text("exit_pod").begins_with(DirectivesPanel.MARK_DONE))
	assert_true(tab.get_row_text("craft_scanner").begins_with(DirectivesPanel.MARK_CURRENT))
	assert_eq(tab.get_row_text("survey_signal"), DirectivesPanel.LOCKED_TEXT, "later steps stay hidden")
	assert_eq(tab.get_selected(), "craft_scanner", "opens on the current directive")
	assert_eq(tab.get_line_text(), svc.get_def("craft_scanner").text)
	assert_eq(tab.get_count_text(), DirectivesPanel.COUNT_TEXT % [1, svc.chain.size()])
	host.world.inventory.server_give(KEY, "scanner", 1)
	assert_true(tab.get_row_text("craft_scanner").begins_with(DirectivesPanel.MARK_DONE), "refreshes on change")
	ui.close_screen()


func test_settings_panel_has_hints_toggle() -> void:
	var panel := SettingsPanel.new()
	add_child_autofree(panel)
	await wait_process_frames(1)
	var toggle := panel.get_show_hints_toggle()
	assert_true(toggle.button_pressed)
	toggle.button_pressed = false
	assert_false(bool(Settings.get_value("show_hints", true)))


func test_first_print_redirects_both_displays_and_selects_scanner() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	var w := host.world
	w.story.directives.server_complete(KEY, "exit_pod")
	ui.get_hud()._poll()
	assert_eq(ui.get_hud().get_compass().objective_poi, "crash_site")
	w.inventory.server_give(KEY, "plant_fiber", 1)
	w.inventory.server_give(KEY, "scrap_metal", 2)
	ui.get_hud()._poll()
	assert_eq(ui.get_hud().get_compass().objective_poi, "pod")
	ui.open_screen("map")
	assert_eq((ui.get_screen("map") as MapScreen).get_map().objective_poi, "pod")
	ui.close_screen()
	var eid := int(w.building.get_pod_fixtures()["pod_workbench"])
	ui.open_screen("crafting", {"station": CraftingService.POD_STATION, "entity_id": eid})
	await wait_process_frames(3)
	var panel := (ui.get_screen("crafting") as CraftingScreen)._panel_crafting
	assert_eq(panel.get_selected_recipe_id(), "scanner")
	var tile: Button = panel._tiles["scanner"]
	panel._request_stock()
	await wait_process_frames(3)
	assert_same(panel._tiles["scanner"], tile, "unchanged stock should leave the UI intact")


func test_solo_reads_and_confirms_without_losing_time() -> void:
	var r := await _make_ui()
	var host: Session = r[0]
	var ui: GameUI = r[1]
	var story := host.world.story
	story.server_grant_log(KEY, StoryService.ANSWER)
	var reader := ui.get_current_screen() as LogsScreen
	assert_not_null(reader)
	assert_true(get_tree().paused)
	assert_true((reader._decision.get_child(1).get_child(2) as Button).disabled)
	reader._preview(StoryService.LIFT)
	assert_eq(story.route, "")
	ui.close_screen()
	assert_false(get_tree().paused)
	ui.open_screen("log")
	assert_eq(reader._selected, StoryService.ANSWER)
	reader._preview(StoryService.GARDEN)
	(reader._decision.get_child(1).get_child(0) as Button).pressed.emit()
	assert_eq(story.route, StoryService.GARDEN)
	ui.open_screen("crafting")
	assert_false(get_tree().paused)
	ui.close_screen()
