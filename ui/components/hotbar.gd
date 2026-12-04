class_name Hotbar
extends HBoxContainer
## 8-slot hotbar at the bottom of the screen: items from the local inventory slots 0..7, the
## player's selected slot highlighted.

const SLOTS := 8

var _world: World
var _player: Player
var _views: Array[InventorySlotView] = []
var _key_labels: Array[Label] = []


func _init() -> void:
	add_theme_constant_override(&"separation", 6)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func setup(world: World) -> void:
	_world = world
	for i in SLOTS:
		var v := InventorySlotView.new()
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(v)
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
	refresh()


func _on_selected(_i: int) -> void:
	refresh()


func get_views() -> Array[InventorySlotView]:
	return _views


func refresh() -> void:
	var inv: Inventory = _world.inventory.get_local_inventory() if _world != null and _world.inventory != null else null
	var selected := _player.selected_slot if _player != null and is_instance_valid(_player) else 0
	for i in _views.size():
		_views[i].set_stack(inv.get_slot(i) if inv != null else {})
		_views[i].theme_type_variation = &"SlotSelected" if i == selected else &"HotbarSlot"
