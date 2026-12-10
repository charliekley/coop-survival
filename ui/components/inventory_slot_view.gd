class_name InventorySlotView
extends PanelContainer
## One inventory slot: icon, count, drag & drop source/target, click handling via InventoryActions.

const DRAG_KIND := "inventory_stack"
const DRAG_PREVIEW_SIZE := Vector2(48, 48)
const HOVER_BRIGHTEN := Color(1.25, 1.25, 1.25)

var inventory_id: String = ""
var index: int = 0
var is_hotbar: bool = false
var actions: InventoryActions
var caption: String = ""
## Free-form overlay for extra labels (e.g. the hotbar key number).
var overlay: Control

var _icon: ItemIconView
var _count: Label
var _caption_label: Label
var _stack: Dictionary = {}


func _init() -> void:
	custom_minimum_size = UiStyle.SLOT_SIZE
	mouse_filter = Control.MOUSE_FILTER_STOP
	_icon = ItemIconView.new()
	_icon.custom_minimum_size = Vector2(40, 40)
	add_child(_icon)
	overlay = Control.new()
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)
	_count = Label.new()
	_count.theme_type_variation = UiStyle.VARIATION_SMALL
	_count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_count.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_count.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_count.grow_vertical = Control.GROW_DIRECTION_BEGIN
	overlay.add_child(_count)
	_caption_label = Label.new()
	_caption_label.theme_type_variation = UiStyle.VARIATION_SMALL
	_caption_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_caption_label.modulate = UiStyle.COLOR_DIM
	_caption_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	overlay.add_child(_caption_label)
	mouse_entered.connect(func() -> void: self_modulate = HOVER_BRIGHTEN)
	mouse_exited.connect(func() -> void: self_modulate = Color.WHITE)


func setup(p_inv_id: String, p_index: int, p_actions: InventoryActions, p_hotbar: bool = false, p_caption: String = "") -> void:
	inventory_id = p_inv_id
	index = p_index
	actions = p_actions
	is_hotbar = p_hotbar
	caption = p_caption
	if actions != null:
		actions.picked_changed.connect(_update_style)
		actions.selection_changed.connect(_update_style)
	_update_style()


func set_stack(stack: Dictionary) -> void:
	_stack = stack
	var item_id := str(stack.get("id", ""))
	_icon.visible = item_id != ""
	_icon.set_item(item_id)
	var n := int(stack.get("count", 0))
	_count.text = str(n) if n > 1 else ""
	_caption_label.text = caption if item_id == "" else ""
	if item_id == "":
		tooltip_text = caption
	else:
		var def := Content.get_item(item_id) if Content.has_item(item_id) else null
		tooltip_text = Content.item_name(item_id) + ("\n" + def.description if def != null and def.description != "" else "")
	_update_style()


func current_stack() -> Dictionary:
	return _stack


func _update_style() -> void:
	var variation := &"HotbarSlot" if is_hotbar else &"SlotPanel"
	if actions != null and (actions.is_picked(inventory_id, index) or actions.is_selected(inventory_id, index)):
		variation = &"SlotSelected"
	theme_type_variation = variation


func _gui_input(event: InputEvent) -> void:
	if actions == null:
		return
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed and (mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT):
		actions.click_slot(inventory_id, index, mb.button_index, mb.shift_pressed)
		accept_event()


func _get_drag_data(_at_position: Vector2) -> Variant:
	if _stack.is_empty() or actions == null:
		return null
	actions.clear_picked()
	var preview := ItemIconView.new()
	preview.custom_minimum_size = DRAG_PREVIEW_SIZE
	preview.size = DRAG_PREVIEW_SIZE
	preview.set_item(str(_stack["id"]))
	var holder := Control.new()
	holder.add_child(preview)
	preview.position = -DRAG_PREVIEW_SIZE * 0.5
	set_drag_preview(holder)
	return {"kind": DRAG_KIND, "inv": inventory_id, "slot": index, "id": _stack["id"], "count": _stack["count"]}


func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	if actions == null or not (data is Dictionary):
		return false
	var d: Dictionary = data
	return d.get("kind", "") == DRAG_KIND and not (d["inv"] == inventory_id and d["slot"] == index)


func _drop_data(_at_position: Vector2, data: Variant) -> void:
	var d: Dictionary = data
	actions.move(str(d["inv"]), int(d["slot"]), inventory_id, index)
