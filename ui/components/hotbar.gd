class_name Hotbar
extends VBoxContainer
## 8-slot hotbar at the bottom of the screen: items from the local inventory slots 0..7, the
## player's selected slot highlighted. Switching to a slot (or a new item landing in the selected
## slot) shows the item's name and how to use it just above the bar for a moment.

const SLOTS := 8
## Seconds the caption stays fully visible, then how long it takes to fade.
const CAPTION_HOLD := 2.2
const CAPTION_FADE := 0.6
const EMPTY_CAPTION := "Empty hand"
const CAPTION_PLATE := Color(0.03, 0.06, 0.08, 0.55)

var _world: World
var _player: Player
var _views: Array[InventorySlotView] = []
var _key_labels: Array[Label] = []
var _row: HBoxContainer
var _caption: PanelContainer
var _caption_name: Label
var _caption_usage: Label
var _caption_tween: Tween
## Item id last shown for the selected slot ("" = empty), so refills don't re-announce.
var _shown_id: String = "<none>"
var _shown_slot: int = -1


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override(&"separation", 4)
	# A soft dark plate behind the caption so it reads on bright sand and sky.
	_caption = PanelContainer.new()
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_caption.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_caption.modulate.a = 0.0
	var plate := StyleBoxFlat.new()
	plate.bg_color = CAPTION_PLATE
	plate.set_corner_radius_all(8)
	plate.content_margin_left = 14
	plate.content_margin_right = 14
	plate.content_margin_top = 2
	plate.content_margin_bottom = 4
	_caption.add_theme_stylebox_override(&"panel", plate)
	add_child(_caption)
	var lines := VBoxContainer.new()
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lines.add_theme_constant_override(&"separation", 0)
	_caption.add_child(lines)
	_caption_name = UiStyle.label("", UiStyle.VARIATION_HEADER)
	_caption_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption_name.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0.9))
	_caption_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lines.add_child(_caption_name)
	_caption_usage = UiStyle.label("", UiStyle.VARIATION_SMALL)
	_caption_usage.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption_usage.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0.9))
	_caption_usage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lines.add_child(_caption_usage)
	_row = HBoxContainer.new()
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.add_theme_constant_override(&"separation", 6)
	_row.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(_row)


func setup(world: World) -> void:
	_world = world
	for i in SLOTS:
		var v := InventorySlotView.new()
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_row.add_child(v)
		v.setup("", i, null, true)
		var k := UiStyle.label(str(i + 1), UiStyle.VARIATION_SMALL)
		k.modulate = UiStyle.COLOR_DIM
		k.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.overlay.add_child(k)
		_views.append(v)
		_key_labels.append(k)
	if world.inventory != null:
		world.inventory.inventory_changed.connect(func(_id: String) -> void: refresh())
	refresh()


func bind_player(player: Player) -> void:
	_player = player
	if not player.selected_slot_changed.is_connected(_on_selected):
		player.selected_slot_changed.connect(_on_selected)
	# Joining or respawning shouldn't announce whatever is already in hand.
	_shown_slot = player.selected_slot
	_shown_id = _selected_item_id()
	refresh()


func _on_selected(_i: int) -> void:
	refresh()


func get_views() -> Array[InventorySlotView]:
	return _views


## The caption currently shown above the bar ("" when faded out).
func get_caption_text() -> String:
	return _caption_name.text if _caption.modulate.a > 0.01 else ""


func refresh() -> void:
	var inv := _inventory()
	var selected := _selected_slot()
	for i in _views.size():
		_views[i].set_stack(inv.get_slot(i) if inv != null else {})
		_views[i].theme_type_variation = &"SlotSelected" if i == selected else &"HotbarSlot"
	if _player == null:
		return
	var item_id := _selected_item_id()
	if selected != _shown_slot or item_id != _shown_id:
		_shown_slot = selected
		_shown_id = item_id
		_show_caption(item_id)


func _show_caption(item_id: String) -> void:
	var def: ItemDef = Content.get_item(item_id) if item_id != "" and Content.has_item(item_id) else null
	_caption_name.text = Content.item_name(item_id) if item_id != "" else EMPTY_CAPTION
	_caption_usage.text = def.usage if def != null else ""
	_caption_usage.visible = _caption_usage.text != ""
	if _caption_tween != null:
		_caption_tween.kill()
	_caption.modulate.a = 1.0
	if not is_inside_tree():
		return
	_caption_tween = create_tween()
	_caption_tween.tween_interval(CAPTION_HOLD)
	_caption_tween.tween_property(_caption, "modulate:a", 0.0, CAPTION_FADE)


func _inventory() -> Inventory:
	return _world.inventory.get_local_inventory() if _world != null and _world.inventory != null else null


func _selected_slot() -> int:
	return _player.selected_slot if _player != null and is_instance_valid(_player) else 0


func _selected_item_id() -> String:
	var inv := _inventory()
	if inv == null:
		return ""
	var stack := inv.get_slot(_selected_slot())
	return str(stack.get("id", "")) if not stack.is_empty() else ""
