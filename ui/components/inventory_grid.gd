class_name InventoryGrid
extends GridContainer
## Grid of InventorySlotViews bound to one inventory id. Rebuilds when the inventory is (re)sized,
## refreshes on `inventory_changed`. Shows nothing while the inventory is unknown (not replicated yet).

var inventory_id: String = ""
var hotbar_count: int = 0
var captions: PackedStringArray = []

var _world: World
var _actions: InventoryActions
var _slots: Array[InventorySlotView] = []


func setup(world: World, actions: InventoryActions, inv_id: String, p_columns: int, p_hotbar_count: int = 0, p_captions: PackedStringArray = PackedStringArray()) -> void:
	_world = world
	_actions = actions
	columns = p_columns
	hotbar_count = p_hotbar_count
	captions = p_captions
	if world != null and world.inventory != null and not world.inventory.inventory_changed.is_connected(_on_inventory_changed):
		world.inventory.inventory_changed.connect(_on_inventory_changed)
	bind_inventory(inv_id)


## Point the grid at another inventory (e.g. a different container).
func bind_inventory(inv_id: String) -> void:
	inventory_id = inv_id
	_rebuild()


func get_slot_views() -> Array[InventorySlotView]:
	return _slots


func refresh() -> void:
	var inv := _get_inventory()
	var n := inv.size() if inv != null else 0
	if n != _slots.size():
		_rebuild()
		return
	for i in n:
		_slots[i].set_stack(inv.get_slot(i))


func _get_inventory() -> Inventory:
	if _world == null or _world.inventory == null or inventory_id == "":
		return null
	return _world.inventory.get_inventory(inventory_id)


func _rebuild() -> void:
	_slots.clear()
	UiStyle.clear_children(self)
	var inv := _get_inventory()
	if inv == null:
		return
	for i in inv.size():
		var view := InventorySlotView.new()
		add_child(view)
		view.setup(inventory_id, i, _actions, i < hotbar_count, captions[i] if i < captions.size() else "")
		view.set_stack(inv.get_slot(i))
		_slots.append(view)


func _on_inventory_changed(changed_id: String) -> void:
	if changed_id == inventory_id:
		refresh()
