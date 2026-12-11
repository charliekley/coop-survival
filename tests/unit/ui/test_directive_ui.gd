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
	assert_true(panel.get_title().begins_with("POD SYSTEMS"), "the pod computer speaks")
	assert_false(hud.get_objective_panel().visible, "objective card waits for the chain")
	svc.server_complete(KEY, "exit_pod")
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
	assert_eq(svc.get_current(KEY).id, "scan_fabricator", "progress still tracks with hints off")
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
	assert_true(tab.get_row_text("scan_fabricator").begins_with(DirectivesPanel.MARK_CURRENT))
	assert_eq(tab.get_row_text("survey_signal"), DirectivesPanel.LOCKED_TEXT, "later steps stay hidden")
	assert_eq(tab.get_selected(), "scan_fabricator", "opens on the current directive")
	assert_eq(tab.get_line_text(), svc.get_def("scan_fabricator").text)
	assert_eq(tab.get_count_text(), DirectivesPanel.COUNT_TEXT % [1, svc.chain.size()])
	host.world.unlocks.server_unlock(KEY, "bp_fabricator")
	assert_true(tab.get_row_text("scan_fabricator").begins_with(DirectivesPanel.MARK_DONE), "refreshes on change")
	ui.close_screen()


func test_settings_panel_has_hints_toggle() -> void:
	var panel := SettingsPanel.new()
	add_child_autofree(panel)
	await wait_process_frames(1)
	var toggle := panel.get_show_hints_toggle()
	assert_true(toggle.button_pressed)
	toggle.button_pressed = false
	assert_false(bool(Settings.get_value("show_hints", true)))
