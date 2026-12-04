class_name ContainerScreen
extends UiScreen
## Storage container: container grid next to the player's backpack. Opened with
## {"inventory_id", "title"}; asks the server for updates with request_open / request_close.

const GRID_COLUMNS := 8

var actions: InventoryActions

var _container_grid: InventoryGrid
var _player_grid: InventoryGrid
var _container_id: String = ""


func _init() -> void:
	screen_id = "container"
	title = "Container"
	super._init()


func _build_body(body: VBoxContainer) -> void:
	actions = InventoryActions.new(world)
	var row := HBoxContainer.new()
	body.add_child(row)
	var left := VBoxContainer.new()
	row.add_child(left)
	left.add_child(UiStyle.label("Container", UiStyle.VARIATION_DIM))
	_container_grid = InventoryGrid.new()
	left.add_child(_container_grid)
	row.add_child(VSeparator.new())
	var right := VBoxContainer.new()
	row.add_child(right)
	right.add_child(UiStyle.label("Backpack", UiStyle.VARIATION_DIM))
	_player_grid = InventoryGrid.new()
	right.add_child(_player_grid)
	_player_grid.setup(world, actions, actions.local_inv_id(), GRID_COLUMNS, InventoryActions.HOTBAR_COUNT)
	_container_grid.setup(world, actions, "", GRID_COLUMNS)


func _on_open(p_data: Dictionary) -> void:
	_container_id = str(p_data.get("inventory_id", ""))
	actions.clear_all()
	actions.quick_targets = {_container_id: actions.local_inv_id(), actions.local_inv_id(): _container_id}
	if world != null and world.inventory != null and _container_id != "":
		world.inventory.request_open(_container_id)
	_container_grid.bind_inventory(_container_id)
	_player_grid.bind_inventory(actions.local_inv_id())


func _on_close() -> void:
	if world != null and world.inventory != null and _container_id != "":
		world.inventory.request_close(_container_id)
	actions.clear_all()
	_container_id = ""


func _get_title() -> String:
	return str(data.get("title", "Container"))
