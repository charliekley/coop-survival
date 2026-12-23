class_name MachineScreen
extends UiScreen
## Machine panel: name, power state, status, progress, network stats and the machine's input /
## output inventories next to the player's backpack. Opened with {"entity_id"}.

const GRID_COLUMNS := 4
const PLAYER_COLUMNS := 8
const REFRESH_INTERVAL := 0.25

## Width of the "what this machine does" line (wraps).
const DESC_WIDTH := 520.0
var actions: InventoryActions

var _entity_id: int = 0
var _node: Node
var _in_id: String = ""
var _out_id: String = ""
var _status: Label
var _detail: Label
var _desc: Label
var _power: Label
var _net: Label
var _progress: ProgressBar
var _in_box: VBoxContainer
var _out_box: VBoxContainer
var _in_grid: InventoryGrid
var _out_grid: InventoryGrid
var _player_grid: InventoryGrid
var _config: MachineConfigPanel
var _config_text: String = ""
var _accum: float = 0.0
var _in_label: Label
var _action: Button


func _init() -> void:
	screen_id = "machine"
	title = "Machine"
	super._init()


func _build_body(body: VBoxContainer) -> void:
	actions = InventoryActions.new(world)
	_desc = UiStyle.label("", UiStyle.VARIATION_DIM)
	_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc.custom_minimum_size.x = DESC_WIDTH
	body.add_child(_desc)
	_status = UiStyle.label("")
	body.add_child(_status)
	_detail = UiStyle.label("", UiStyle.VARIATION_DIM)
	body.add_child(_detail)
	_power = UiStyle.label("")
	body.add_child(_power)
	_net = UiStyle.label("", UiStyle.VARIATION_DIM)
	body.add_child(_net)
	_progress = ProgressBar.new()
	_progress.max_value = 1.0
	_progress.custom_minimum_size.y = 22
	body.add_child(_progress)
	_config = MachineConfigPanel.new()
	_config.name = "Config"
	_config.setup(world)
	body.add_child(_config)
	_action = UiStyle.button("")
	_action.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_action.pressed.connect(_on_action)
	body.add_child(_action)
	var row := HBoxContainer.new()
	body.add_child(row)
	_in_box = VBoxContainer.new()
	row.add_child(_in_box)
	_in_label = UiStyle.label("Input", UiStyle.VARIATION_DIM)
	_in_box.add_child(_in_label)
	_in_grid = InventoryGrid.new()
	_in_box.add_child(_in_grid)
	_out_box = VBoxContainer.new()
	row.add_child(_out_box)
	_out_box.add_child(UiStyle.label("Output", UiStyle.VARIATION_DIM))
	_out_grid = InventoryGrid.new()
	_out_box.add_child(_out_grid)
	row.add_child(VSeparator.new())
	var right := VBoxContainer.new()
	row.add_child(right)
	right.add_child(UiStyle.label("Backpack", UiStyle.VARIATION_DIM))
	_player_grid = InventoryGrid.new()
	right.add_child(_player_grid)
	_in_grid.setup(world, actions, "", GRID_COLUMNS)
	_out_grid.setup(world, actions, "", GRID_COLUMNS)
	_player_grid.setup(world, actions, actions.local_inv_id(), PLAYER_COLUMNS, InventoryActions.HOTBAR_COUNT)


func _on_open(p_data: Dictionary) -> void:
	_entity_id = int(p_data.get("entity_id", 0))
	_node = world.building.get_piece_node(_entity_id) if world != null and world.building != null else null
	_in_id = ""
	_out_id = ""
	var piece := Content.get_build_piece(str(_node.get_meta("piece_id", ""))) if _node != null else null
	_desc.text = piece.description if piece != null else ""
	_desc.visible = _desc.text != ""
	if _node != null:
		if _node.has_method("get_input_inventory_id"):
			_in_id = str(_node.call("get_input_inventory_id"))
		if _node.has_method("get_output_inventory_id"):
			_out_id = str(_node.call("get_output_inventory_id"))
		if _node.has_method("get_inventory_ids"):
			# Machines without slots (battery, pole, solar) have no buffers to show.
			var owned: PackedStringArray = _node.call("get_inventory_ids")
			_in_id = _in_id if owned.has(_in_id) else ""
			_out_id = _out_id if owned.has(_out_id) else ""
	actions.clear_all()
	var local := actions.local_inv_id()
	actions.quick_targets = {local: _in_id if _in_id != "" else _out_id}
	if _in_id != "":
		actions.quick_targets[_in_id] = local
	if _out_id != "":
		actions.quick_targets[_out_id] = local
	for id: String in [_in_id, _out_id]:
		if id != "" and world != null and world.inventory != null:
			world.inventory.request_open(id)
	_in_grid.bind_inventory(_in_id)
	_out_grid.bind_inventory(_out_id)
	_player_grid.bind_inventory(local)
	_in_box.visible = _in_id != ""
	_out_box.visible = _out_id != ""
	_config.show_machine(_node)
	_config_text = str(_node.get("settings_text")) if _node != null else ""
	_update_info()


func _on_close() -> void:
	for id: String in [_in_id, _out_id]:
		if id != "" and world != null and world.inventory != null:
			world.inventory.request_close(id)
	actions.clear_all()
	_node = null


func _get_title() -> String:
	var node: Node = world.building.get_piece_node(int(data.get("entity_id", 0))) if world != null and world.building != null else null
	if node != null:
		var def: Variant = node.get("machine_def")
		if def is MachineDef and (def as MachineDef).display_name != "":
			return (def as MachineDef).display_name
		var piece := Content.get_build_piece(str(node.get_meta("piece_id", "")))
		if piece != null and piece.display_name != "":
			return piece.display_name
	return "Machine"


func _process(delta: float) -> void:
	if not visible:
		return
	_accum += delta
	if _accum >= REFRESH_INTERVAL:
		_accum = 0.0
		_update_info()


func _on_action() -> void:
	if _node is Machine and is_instance_valid(_node) and world != null and world.power != null:
		var action := (_node as Machine).get_panel_action()
		if action.has("request"):
			world.power.request_configure(_entity_id, action["request"])


func _update_info() -> void:
	if _node == null or not is_instance_valid(_node):
		_status.text = "Machine unavailable."
		_detail.visible = false
		_power.text = ""
		_net.text = ""
		_progress.visible = false
		_action.visible = false
		return
	_detail.visible = _node.has_method("get_detail_text")
	if _detail.visible:
		_detail.text = str(_node.call("get_detail_text"))
	var settings := str(_node.get("settings_text"))
	if settings != _config_text:
		_config_text = settings
		_config.show_machine(_node)
	var action := (_node as Machine).get_panel_action() if _node is Machine else {}
	_action.visible = not action.is_empty()
	_action.text = str(action.get("text", ""))
	_action.tooltip_text = str(action.get("hint", ""))
	_in_label.text = str(action.get("storage_label", "Input"))
	var powered := bool(_node.get("powered"))
	var text := str(_node.get("status_text"))
	_status.text = "Status: " + (text if text != "" else "idle")
	_power.text = "Power: " + ("online" if powered else "offline")
	_power.theme_type_variation = UiStyle.VARIATION_GOOD if powered else UiStyle.VARIATION_WARN
	_progress.visible = true
	_progress.value = clampf(float(_node.get("progress")), 0.0, 1.0)
	if world != null and world.power != null and _node is Machine:
		var st := world.power.get_network_stats(_node as Machine)
		_net.text = "Network: %.0f produced / %.0f consumed (%d machines)" % [float(st.get("produced", 0.0)), float(st.get("consumed", 0.0)), int(st.get("machines", 0))]
