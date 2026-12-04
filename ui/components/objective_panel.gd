class_name ObjectivePanel
extends PanelContainer
## Top-left HUD card with the current guided objective ("Next: ..."). Pure presentation: progress is
## derived from replicated state by ObjectiveList; refreshed by the HUD's poll.

const WIDTH := 330.0
const DONE_FLASH_S := 2.5
const BG := Color(0.04, 0.07, 0.1, 0.55)

var list: ObjectiveList
var _title: Label
var _text: Label
var _index: int = -1
var _flash_until: float = 0.0


func _init() -> void:
	list = ObjectiveList.load_default()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(WIDTH, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = BG
	sb.set_content_margin_all(8)
	sb.set_corner_radius_all(4)
	add_theme_stylebox_override(&"panel", sb)
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(v)
	_title = UiStyle.label("", UiStyle.VARIATION_SMALL)
	_title.add_theme_color_override(&"font_color", UiStyle.COLOR_TEAL)
	v.add_child(_title)
	_text = UiStyle.label("")
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size = Vector2(WIDTH - 16.0, 0)
	v.add_child(_text)
	visible = false


## Re-evaluates progress for `player_key`. Returns the current objective index.
func refresh(world: World, player_key: String) -> int:
	var n := list.objectives.size()
	var idx := list.current_index(world, player_key)
	var now := Time.get_ticks_msec() * 0.001
	if _index >= 0 and idx > _index:
		_flash_until = now + DONE_FLASH_S
	_index = idx
	if now < _flash_until:
		_title.text = "OBJECTIVE COMPLETE"
		_title.add_theme_color_override(&"font_color", UiStyle.COLOR_GREEN)
	else:
		_title.text = "NEXT  %d/%d" % [mini(idx + 1, n), n]
		_title.add_theme_color_override(&"font_color", UiStyle.COLOR_TEAL)
	visible = idx < n or now < _flash_until
	_text.text = list.objectives[idx].text if idx < n else "All objectives done. Explore!"
	return idx


## The current objective, or null when all are done.
func get_current() -> ObjectiveDef:
	return list.objectives[_index] if _index >= 0 and _index < list.objectives.size() else null


func get_text() -> String:
	return _text.text
