class_name ItemIconView
extends Control
## Draws an item icon (generated or authored) plus initials when generated.

var _tex: TextureRect
var _label: Label
var _item_id: String = ""
## "+3" on bred seeds, made the first time this view shows one.
var _badge: Label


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
	var badge := "+%d" % SeedGenes.rank(item_id) if SeedGenes.is_bred(item_id) else ""
	if item_id != DroneCharge.ITEM and DroneCharge.is_drone(item_id):
		badge = "%d%%" % DroneCharge.percent_of(item_id)
	_set_badge(badge)
	if item_id == "":
		_tex.texture = null
		_label.text = ""
		return
	_tex.texture = ItemIcons.get_icon(item_id)
	_label.text = ItemIcons.initials(item_id) if ItemIcons.needs_initials(item_id) else ""


func _set_badge(text: String) -> void:
	if _badge == null:
		if text == "":
			return
		_badge = UiStyle.label("", UiStyle.VARIATION_SMALL)
		_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_badge.modulate = UiStyle.COLOR_TEAL
		_badge.add_theme_constant_override(&"outline_size", 5)
		_badge.add_theme_color_override(&"font_outline_color", Color(0.02, 0.08, 0.12))
		_badge.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
		_badge.offset_top = -6
		_badge.offset_right = 0
		_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		add_child(_badge)
	_badge.text = text


func get_item_id() -> String:
	return _item_id


func get_initials_text() -> String:
	return _label.text


## Icon for things that are not items (building pieces, blueprints): tinted square + initials.
func set_generated(tint: Color, initials_text: String) -> void:
	_item_id = ""
	_set_badge("")
	_tex.texture = ItemIcons.get_tinted_icon(tint)
	_label.text = initials_text
