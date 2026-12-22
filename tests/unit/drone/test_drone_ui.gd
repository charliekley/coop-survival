extends DroneTest
## The drone's readout, the map row and the marks, on the real HUD.

const GAME_UI := preload("res://ui/game_ui.tscn")

var host: Session
var ui: GameUI


func before_each() -> void:
	await super.before_each()
	host = await start_host({}, KEY, true)
	ui = GAME_UI.instantiate()
	add_child(ui)
	ui.bind_session(host)
	put_player(host, KEY, open_spot(host))
	await wait_physics_frames(6)


func after_each() -> void:
	if is_instance_valid(ui):
		ui.free()
	await super.after_each()


func after_all() -> void:
	UiStyle.clear_cache()
	ItemIcons.clear_cache()


func _hud() -> Hud:
	return ui.find_children("*", "Hud", true, false)[0] as Hud


func test_readout_only_while_flying() -> void:
	var hud := _hud()
	var gauge := hud.get_drone_gauge()
	assert_false(gauge.visible)
	var d := launch(host)
	await wait_physics_frames(3)
	gauge.refresh()
	assert_true(gauge.visible)
	assert_false(hud.get_hotbar().visible, "nothing to pick up there")
	assert_eq(gauge.get_note(), "")
	d.charge = 0.1
	gauge.refresh()
	assert_eq(gauge.get_note(), "Battery low")
	d.heat = 0.6
	gauge.refresh()
	assert_string_contains(gauge.get_note(), "Overheating")
	assert_lte(gauge.get_combined_minimum_size().y, 420.0, "clear of the clock and messages on a 720 line window")
	host.world.power.drones.request_release()
	gauge.refresh()
	assert_false(gauge.visible)
	assert_true(hud.get_hotbar().visible)


func test_map_lists_it_with_recall() -> void:
	host.world.unlocks.server_unlock(KEY, "bp_fabricator")
	var d := launch(host)
	await wait_physics_frames(3)
	host.world.power.drones.server_knock_down(d, "")
	assert_true(await eventually(func() -> bool: return d.state == Drone.State.GROUNDED, 5.0))
	ui.open_screen("map")
	await wait_frames(3)
	var names := ui.find_children("*", "Button", true, false).map(func(b: Node) -> String: return (b as Button).text)
	assert_has(names, "Recall")


func test_static_grows_as_the_link_fades() -> void:
	assert_eq(DroneOverlay.static_strength(0.9), 0.0)
	assert_gt(DroneOverlay.static_strength(0.1), DroneOverlay.static_strength(0.3))
	assert_eq(DroneOverlay.static_strength(0.0), 1.0)
