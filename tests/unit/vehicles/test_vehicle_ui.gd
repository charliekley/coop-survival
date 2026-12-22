extends VehicleTest
## The driver's readout, the vehicle screen, and the chart's row with pin and recall.

const GAME_UI := preload("res://ui/game_ui.tscn")
const KEY := "local:host"
var _ui: GameUI
var _w: World
var _v: Vehicle


func after_each() -> void:
	if is_instance_valid(_ui):
		_ui.free()
	await super.after_each()


func after_all() -> void:
	UiStyle.clear_cache()
	ItemIcons.clear_cache()


func _start() -> void:
	var host := await start_host({}, KEY, true)
	_w = host.world
	_w.creatures.ai_enabled = false
	_ui = GAME_UI.instantiate() as GameUI
	add_child(_ui)
	_ui.bind_session(host)
	_v = await place_vehicle(host, "scout", _w.environment.get_poi("crash_site") + Vector3(30, 0, 30))
	put_player(host, KEY, _v.global_position + Vector3(2.5, 0.5, 0))
	await wait_physics_frames(5)


func test_gauge_shows_only_in_the_seat() -> void:
	await _start()
	var gauge := _ui.get_hud().get_vehicle_gauge()
	gauge.refresh()
	assert_false(gauge.visible)
	_w.power.vehicles.server_seat(KEY, _v.entity_id)
	gauge.refresh()
	assert_true(gauge.visible)
	assert_eq(gauge.get_vehicle(), _v)
	assert_true(gauge._hints.text.contains("Get out"))
	_v.set_charge(0.0)
	gauge.refresh()
	assert_true(gauge._note.visible, "says why it crawls")
	_ui.get_hud()._update_prompt()
	assert_eq(_ui.get_hud().get_prompt_text(), "")
	_w.building.server_remove(_v.entity_id, "")
	await wait_physics_frames(2)
	gauge.refresh()
	assert_false(gauge.visible, "gone with the vehicle")


func test_screen_actions_and_removal() -> void:
	await _start()
	_v.open_panel()
	var screen := _ui.get_screen("vehicle") as VehicleScreen
	assert_true(screen.is_open())
	_w.inventory.server_give(KEY, "power_cell", 1)
	_v.set_charge(0.2)
	screen.refresh()
	assert_false(screen._cell.disabled)
	screen._cell.pressed.emit()
	await wait_physics_frames(3)
	assert_almost_eq(_v.progress, 1.0, 0.01)
	screen.refresh()
	assert_true(screen._cell.disabled)
	_w.building.server_remove(_v.entity_id, "")
	await wait_seconds(0.5)
	assert_false(screen.is_open(), "closes when the vehicle is gone")


func test_chart_pins_and_recalls() -> void:
	await _start()
	for id: String in Content.blueprints:
		_w.unlocks.server_unlock(KEY, id)
	var map := _ui.get_screen("map") as MapScreen
	_ui.open_screen("map")
	if not map._row.visible:
		_w.crafting.server_craft(KEY, "scanner", "pod_fabricator")
		_ui.close_screen()
		_ui.open_screen("map")
	map._refresh_vehicles()
	assert_eq(map._vehicles.get_child_count(), 1)
	map._pin_vehicle(_v.entity_id)
	assert_lt(map.get_map().waypoint.distance_to(_v.global_position), 0.5)
	map._pin_vehicle(-4)
	var far := clear_spot(_v, _v.dock + Vector3(60, 0, 0))
	_w.power.vehicles.server_jump(_v, far, 0.0)
	var button := Button.new()
	autofree(button)
	map._recall_vehicle(_v.entity_id, button)
	await wait_physics_frames(5)
	assert_lt(_v.global_position.distance_to(_v.dock), 10.0, "back at its dock")
