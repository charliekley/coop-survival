class_name VehicleScreen
extends UiScreen
## A vehicle's own panel: battery, range, hull and what can be done about them on the left, its cargo next to
## the player's backpack on the right. Opened with {"entity_id"}, from the rack or from the seat.

const CARGO_COLUMNS := 6
const PACK_COLUMNS := 6
const SIDE_WIDTH := 268.0
const REFRESH_S := 0.25

var actions: InventoryActions
var _vehicle: Vehicle
var _cargo_id: String = ""
var _wait: float = 0.0
var _status: Label
var _battery: StatBar
var _hull: StatBar
var _range: Label
var _supply: Label
var _cell: Button
var _repair: Button
var _repair_cost: Label
var _cargo: InventoryGrid
var _pack: InventoryGrid


func _init() -> void:
	screen_id = "vehicle"
	title = "Vehicle"
	super._init()


func _build_body(body: VBoxContainer) -> void:
	actions = InventoryActions.new(world)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", UiStyle.SPACING * 2)
	body.add_child(row)
	var side := VBoxContainer.new()
	side.custom_minimum_size.x = SIDE_WIDTH
	row.add_child(side)
	_status = UiStyle.label("", UiStyle.VARIATION_HEADER)
	side.add_child(_status)
	_battery = StatBar.new()
	side.add_child(_battery)
	_battery.setup("Battery", UiStyle.COLOR_TEAL)
	_hull = StatBar.new()
	side.add_child(_hull)
	_hull.setup("Hull", UiStyle.COLOR_TEXT)
	for b: StatBar in [_battery, _hull]:
		b.set_bar_width(SIDE_WIDTH - b.get_chrome_width() - UiStyle.SPACING)
	_range = UiStyle.label("", UiStyle.VARIATION_DIM)
	side.add_child(_range)
	_supply = UiStyle.label("", UiStyle.VARIATION_DIM)
	_supply.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(_supply)
	side.add_child(HSeparator.new())
	_cell = _action_button(side, "Swap in a power cell", VehicleService.ACTION_CELL)
	_repair = _action_button(side, "Repair hull", VehicleService.ACTION_REPAIR)
	_repair_cost = UiStyle.label("", UiStyle.VARIATION_SMALL)
	side.add_child(_repair_cost)
	var free := _action_button(side, "Set on clear ground", VehicleService.ACTION_FREE)
	free.tooltip_text = "Stuck? Lifts it to the nearest open, level spot"
	row.add_child(VSeparator.new())
	var right := HBoxContainer.new()
	right.add_theme_constant_override(&"separation", UiStyle.SPACING * 2)
	row.add_child(right)
	var cargo := VBoxContainer.new()
	right.add_child(cargo)
	var head := HBoxContainer.new()
	cargo.add_child(head)
	var name_label := UiStyle.label("Cargo", UiStyle.VARIATION_DIM)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name_label)
	var take := UiStyle.button("Take all")
	take.pressed.connect(_transfer.bind("take_all"))
	head.add_child(take)
	var deposit := UiStyle.button("Deposit matching")
	deposit.tooltip_text = "Move every backpack stack (not the hotbar) whose item is already on board"
	deposit.pressed.connect(_transfer.bind("deposit"))
	head.add_child(deposit)
	_cargo = InventoryGrid.new()
	cargo.add_child(_cargo)
	_cargo.setup(world, actions, "", CARGO_COLUMNS)
	var pack := VBoxContainer.new()
	right.add_child(pack)
	pack.add_child(UiStyle.label("Backpack", UiStyle.VARIATION_DIM))
	_pack = InventoryGrid.new()
	pack.add_child(_pack)
	_pack.setup(world, actions, actions.local_inv_id(), PACK_COLUMNS, InventoryActions.HOTBAR_COUNT)


func _action_button(parent: Control, text: String, action: String) -> Button:
	var b := UiStyle.button(text)
	b.pressed.connect(_act.bind(action))
	parent.add_child(b)
	return b


func _on_open(p_data: Dictionary) -> void:
	_vehicle = world.power.vehicles.get_vehicle(int(p_data.get("entity_id", 0)))
	if _vehicle == null:
		close_requested.emit()
		return
	_title_label.text = _vehicle.tuning.display_name
	_cargo_id = _vehicle.get_cargo_id()
	actions.clear_all()
	actions.quick_targets = {_cargo_id: actions.local_inv_id(), actions.local_inv_id(): _cargo_id}
	world.inventory.request_open(_cargo_id)
	_cargo.bind_inventory(_cargo_id)
	_pack.bind_inventory(actions.local_inv_id())
	refresh()


func _on_close() -> void:
	if _cargo_id != "":
		world.inventory.request_close(_cargo_id)
	actions.clear_all()
	_cargo_id = ""
	_vehicle = null


func _process(delta: float) -> void:
	if not visible:
		return
	_wait -= delta
	if _wait <= 0.0:
		_wait = REFRESH_S
		refresh()


func refresh() -> void:
	if not is_instance_valid(_vehicle):
		_vehicle = null
		close_requested.emit()
		return
	var v := _vehicle
	_status.text = v.status_text if v.status_text != "" else "Parked"
	_battery.set_value(v.progress, 1.0, "%d%%" % roundi(v.progress * 100.0))
	_hull.set_value(v.hull, 1.0, "%d%%" % roundi(v.hull * 100.0))
	_range.text = "%s left at an easy pace" % VehicleGauge.range_text(v)
	_supply.text = "Charging from the base" if v.demand_now > 0.0 else (
		"Linked to a base" if v.parked and v.is_docked() else "Park within %d m of powered machines to charge" % int(v.tuning.link_range))
	_cell.visible = v.tuning.swaps_cells
	_cell.disabled = v.progress >= VehicleService.CELL_FULL_ENOUGH
	_repair.disabled = v.hull >= 1.0
	_repair_cost.text = UiStyle.format_items(v.tuning.repair_cost)


func _act(action: String) -> void:
	if is_instance_valid(_vehicle):
		world.power.vehicles.request_action(_vehicle.entity_id, action)
		_wait = 0.0


func _transfer(mode: String) -> void:
	if _cargo_id != "":
		world.inventory.request_transfer_all(_cargo_id, mode)
