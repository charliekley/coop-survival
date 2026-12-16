class_name ItemIconView
extends Control
## Draws an item icon (generated or authored) plus initials when generated.

var _tex: TextureRect
var _label: Label
var _item_id: String = ""


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(40, 40)
	_tex = TextureRect.new()
	_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_tex)
	_label = Label.new()
	_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0.8))
	add_child(_label)


func set_item(item_id: String) -> void:
	_item_id = item_id
	if item_id == "":
		_tex.texture = null
		_label.text = ""
		return
	_tex.texture = ItemIcons.get_icon(item_id)
	_label.text = ItemIcons.initials(item_id) if ItemIcons.needs_initials(item_id) else ""


func get_item_id() -> String:
	return _item_id


func get_initials_text() -> String:
	return _label.text


## Icon for things that are not items (building pieces, blueprints): tinted square + initials.
func set_generated(tint: Color, initials_text: String) -> void:
	_item_id = ""
	_tex.texture = ItemIcons.get_tinted_icon(tint)
	_label.text = initials_text
