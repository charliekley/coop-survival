extends GutTest
## The HUD's corner blocks stay clear of the centred compass and hotbar at common window sizes.

const GAME_UI := preload("res://ui/game_ui.tscn")
const SIZES: Array[Vector2] = [Vector2(1280, 720), Vector2(1366, 768), Vector2(1600, 900), Vector2(1920, 1080)]

var _frame: Control


func after_each() -> void:
	if _frame != null:
		_frame.free()
		_frame = null


func _layout_at(window: Vector2) -> Dictionary:
	if _frame != null:
		_frame.free()
	_frame = Control.new()
	var frame := _frame
	frame.size = window
	add_child(frame)
	var ui := GAME_UI.instantiate() as GameUI
	frame.add_child(ui)
	var hud := ui.get_hud()
	hud.reparent(frame)
	hud.visible = true
	hud.get_directive_panel().visible = true
	hud.get("_stats_box").visible = true
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await wait_process_frames(3)
	return hud.get_layout_rects()


func test_corner_blocks_do_not_overlap_centre_blocks() -> void:
	for window: Vector2 in SIZES:
		var r := await _layout_at(window)
		var directive: Rect2 = r["directive"]
		var compass: Rect2 = r["compass"]
		var stats: Rect2 = r["stats"]
		var hotbar: Rect2 = r["hotbar"]
		assert_lt(directive.end.x, compass.position.x, "%s: directive card left of the compass" % window)
		assert_lt(stats.end.x, hotbar.position.x, "%s: stats left of the hotbar" % window)
		assert_gte(compass.size.x, Hud.COMPASS_MIN_WIDTH, "%s: compass stays readable" % window)
		assert_lte(compass.end.x, window.x, "%s: compass on screen" % window)


func test_wide_windows_keep_full_sizes() -> void:
	var r := await _layout_at(Vector2(1920, 1080))
	assert_eq((r["compass"] as Rect2).size.x, Compass.WIDTH)
	assert_eq((r["directive"] as Rect2).size.x, DirectivePanel.WIDTH)


func after_all() -> void:
	UiStyle.clear_cache()
	ItemIcons.clear_cache()
