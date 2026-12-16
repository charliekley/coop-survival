class_name UiScreen
extends Control
## Base class for modal screens (inventory, crafting, build menu, ...). A dimmed full-screen
## overlay with a centered titled panel. GameUI owns the screens, keeps at most one open and
## handles mouse capture / player input lock.
##
## Subclasses override `_build_body(body)`, `_on_open(data)` and `_on_close()`.

signal close_requested
signal toast(text: String)

const DIM_COLOR := Color(0, 0, 0, 0.5)

var screen_id: String = ""
var title: String = ""
var world: World
var session: Session
var data: Dictionary = {}

var _panel: PanelContainer
var _title_label: Label
var _body: VBoxContainer


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = DIM_COLOR
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_panel = PanelContainer.new()
	_panel.custom_minimum_size = UiStyle.SCREEN_MIN_SIZE
	center.add_child(_panel)
	var outer := VBoxContainer.new()
	_panel.add_child(outer)
	var header := HBoxContainer.new()
	outer.add_child(header)
	_title_label = UiStyle.label("", UiStyle.VARIATION_HEADER)
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title_label)
	var close_btn := UiStyle.button("Close")
	close_btn.pressed.connect(func() -> void: close_requested.emit())
	header.add_child(close_btn)
	outer.add_child(HSeparator.new())
	_body = VBoxContainer.new()
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(_body)


## Called once by GameUI after adding the screen to the tree.
func setup(p_world: World, p_session: Session) -> void:
	world = p_world
	session = p_session
	_title_label.text = title
	_build_body(_body)


func open(p_data: Dictionary = {}) -> void:
	data = p_data
	_title_label.text = _get_title()
	visible = true
	_on_open(p_data)


func close() -> void:
	if not visible:
		return
	_on_close()
	visible = false


func is_open() -> bool:
	return visible


func get_local_key() -> String:
	return world.local_player_key() if world != null else ""


func say(text: String) -> void:
	toast.emit(text)


func _get_title() -> String:
	return title


func _build_body(_body_box: VBoxContainer) -> void:
	pass


func _on_open(_p_data: Dictionary) -> void:
	pass


func _on_close() -> void:
	pass


## Wraps content in a scroll container that fills the available space.
static func make_scroll(min_height: float = 0.0) -> ScrollContainer:
	var sc := ScrollContainer.new()
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.custom_minimum_size.y = min_height
	return sc
