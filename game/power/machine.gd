class_name Machine
extends StaticBody3D
## Base class for machine piece roots (generators, extractors, smelters, storage, fabricator).
## Implements the BuildService piece-entity contract. The server simulates (PowerService calls
## pre_tick / machine_tick every physics frame); clients only mirror replicated status.
##
## Replicated (server authority, MultiplayerSynchronizer "StateSync"): see SYNC_PROPS.
## Inventories live in InventoryService: "machine:<id>:in" / "machine:<id>:out" (storage crate:
## "container:<id>"). Removing a machine deletes its inventories (contents are lost).

const SYNC_PROPS: PackedStringArray = [
	"powered", "progress", "status_text", "fuel_left", "output_now", "demand_now", "resource_item",
	"settings_text",
]
const LIGHT_MATERIAL_ON := "res://assets/materials/power/light_on.tres"
const LIGHT_MATERIAL_OFF := "res://assets/materials/power/light_off.tres"
const PERCENT := 100.0
## Physics layer bits ("structure" = layer 3, "interactable" = layer 4).
const LAYER_STRUCTURE := 4
const LAYER_INTERACTABLE := 8
const SYNC_INTERVAL_S := 0.2

const HUM_GENERATOR_BEHAVIOUR := "generator_biomass"
var world: World
var entity_id: int = 0
var machine_def: MachineDef
## Scorch of the shared prop material every machine is drawn with (PropModel).
const MACHINE_SCORCH := 0.15

## Replicated status.
var powered: bool = false:
	set(value):
		if powered != value:
			powered = value
			_show_power()
## 0..1 fraction of the current work cycle.
var progress: float = 0.0
var status_text: String = ""
## Seconds of fuel left (biomass generators).
var fuel_left: float = 0.0
## Power this machine currently produces / wants (watts), for UI and network stats.
var output_now: float = 0.0
var demand_now: float = 0.0
## Item an extractor produces ("" = none found).
var resource_item: String = ""
## Player-chosen configuration (assembler recipe, transfer link ends, sorter rules), as JSON so it
## replicates as one property. Server writes it through server_configure(); read with get_settings().
var settings_text: String = ""

# Cosmetic clock only. Production stays on PowerService ticks.
var _visual_wait := 0.0
var _visual_elapsed := 0.0
var _visual_interval := 0.0
var _wants_power: bool = false
var _transfer_timer: float = 0.0
var _interactable: Interactable
var _light: MeshInstance3D
## Model parts whose lights and screens follow the power.
var _lit_models: Array[PropModel] = []
var _light_state: int = -1
var _mat_on: Material
var _mat_off: Material


func _ready() -> void:
	collision_layer = LAYER_STRUCTURE | LAYER_INTERACTABLE
	collision_mask = 0
	_setup_sync()
	_interactable = _make_interactable()
	_interactable.name = "Interactable"
	_interactable.prompt = "Open"
	add_child(_interactable)
	_interactable.interacted.connect(_on_interacted)
	_light = get_node_or_null(^"StatusLight") as MeshInstance3D
	if DisplayServer.get_name() == "headless" or _light == null:
		set_process(false)
	else:
		_mat_on = load(LIGHT_MATERIAL_ON)
		_mat_off = load(LIGHT_MATERIAL_OFF)
		for c: Node in get_children():
			if c is PropModel:
				_lit_models.append(c as PropModel)
	_show_power.call_deferred()  # after the station has built its meshes


## Lit marks of stations built in code follow the power. Swaps between the two shared prop materials, like
## PropModel.set_lit(), and only when the power comes or goes.
func _show_power() -> void:
	if world == null or not world.wants_visuals():
		return
	var live := powered or machine_def == null or machine_def.power >= 0.0  # nothing to run out of
	var lit := PropModel.material(MACHINE_SCORCH)
	for c: Node in get_children():
		var mi := c as MeshInstance3D
		if mi != null and mi.mesh != null and mi.mesh.get_surface_count() > 0 and mi.mesh.surface_get_material(0) == lit:
			mi.material_override = null if live else PropModel.material(MACHINE_SCORCH, false)


## Override to add replicated properties (subclasses return SYNC_PROPS + their own).
func _sync_props() -> PackedStringArray:
	return SYNC_PROPS


## Override for machines with a custom (dynamic prompt) Interactable, e.g. the farming machines.
func _make_interactable() -> Interactable:
	return Interactable.new()


func _setup_sync() -> void:
	var cfg := SceneReplicationConfig.new()
	for prop: String in _sync_props():
		var path := NodePath(".:" + prop)
		cfg.add_property(path)
		cfg.property_set_spawn(path, true)
		cfg.property_set_replication_mode(path, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	var sync := MultiplayerSynchronizer.new()
	sync.name = "StateSync"
	sync.root_path = NodePath("..")
	sync.replication_config = cfg
	sync.replication_interval = SYNC_INTERVAL_S
	add_child(sync)
	sync.set_multiplayer_authority(1)


static func visual_interval(distance_squared: float) -> float:
	if distance_squared > 55.0 * 55.0:
		return 0.25
	if distance_squared > 26.0 * 26.0:
		return 1.0 / 12.0
	return 0.0


func visual_step(delta: float) -> float:
	_visual_wait -= delta
	if _visual_wait <= 0.0:
		_visual_wait = 0.22 + float(get_instance_id() % 13) * 0.01
		var camera := get_viewport().get_camera_3d()
		_visual_interval = visual_interval(global_position.distance_squared_to(camera.global_position)) if camera != null else 0.0
	_visual_elapsed += delta
	if _visual_elapsed < _visual_interval:
		return 0.0
	var step := _visual_elapsed
	_visual_elapsed = 0.0
	return step


func _process(_delta: float) -> void:
	var state := 1 if powered else 0
	if state != _light_state:
		_light_state = state
		_light.material_override = _mat_on if powered else _mat_off
		for m: PropModel in _lit_models:
			m.set_lit(powered)


## Machines that make a running noise: power consumers and fuel generators (not solar, poles,
## batteries or crates).
static func wants_hum(def: MachineDef) -> bool:
	return def != null and (def.power < 0.0 or def.behaviour == HUM_GENERATOR_BEHAVIOUR)


func _exit_tree() -> void:
	if world != null and is_instance_valid(world) and world.power != null:
		world.power.unregister_machine(self)


func is_server() -> bool:
	return world != null and world.is_server()


# --- Entity contract ---------------------------------------------------------------------------

func on_placed(p_world: World, p_entity_id: int) -> void:
	world = p_world
	entity_id = p_entity_id
	var piece := Content.get_build_piece(str(get_meta("piece_id", "")))
	if piece:
		machine_def = Content.get_machine(piece.machine_id)
	if machine_def == null:
		push_warning("Machine %d has no MachineDef" % entity_id)
		return
	_interactable.prompt = "Open %s" % machine_def.display_name
	_interactable.target_id = entity_id
	if is_server():
		_create_inventories()
	world.power.register_machine(self)


## Server, before the node is freed. Inventory contents are deleted (nothing is given back).
func on_removed() -> void:
	if world == null:
		return
	if is_server():
		for id: String in get_inventory_ids():
			world.inventory.server_remove_inventory(id)
	world.power.unregister_machine(self)


func serialize_entity() -> Dictionary:
	var d := {"progress": progress, "fuel_left": fuel_left}
	if settings_text != "":
		d["settings"] = get_settings()
	return d


func deserialize_entity(data: Dictionary) -> void:
	progress = float(data.get("progress", 0.0))
	fuel_left = float(data.get("fuel_left", 0.0))
	var s: Variant = data.get("settings", {})
	if s is Dictionary and not (s as Dictionary).is_empty():
		_apply_settings(s as Dictionary)


# --- Configuration (assembler, transfer link, sorter) --------------------------------------------

## The replicated configuration (empty when none). Every peer.
func get_settings() -> Dictionary:
	if settings_text == "":
		return {}
	var parsed: Variant = JSON.parse_string(settings_text)
	return parsed if parsed is Dictionary else {}


## Whether players can configure this machine (PowerService.request_configure).
func is_configurable() -> bool:
	return false


## Server: validate a player's configuration request and apply it. Returns "" or a refusal reason.
## Subclasses override validate_settings(); everything JSON-safe.
func server_configure(player_key: String, data: Dictionary) -> String:
	if not is_configurable():
		return "Nothing to configure"
	var clean := validate_settings(player_key, data)
	if clean.has("error"):
		return str(clean["error"])
	_apply_settings(clean)
	return ""


## Server: the cleaned settings for `data`, or {"error": reason}.
func validate_settings(_player_key: String, _data: Dictionary) -> Dictionary:
	return {"error": "Nothing to configure"}


## Server (and loading): store settings and replicate them.
func _apply_settings(data: Dictionary) -> void:
	settings_text = JSON.stringify(data) if not data.is_empty() else ""
	_on_settings_changed()


func _on_settings_changed() -> void:
	pass


# --- Inventories ---------------------------------------------------------------------------------

func get_input_inventory_id() -> String:
	return "machine:%d:in" % entity_id


func get_output_inventory_id() -> String:
	return "machine:%d:out" % entity_id


## Every inventory id this machine owns.
func get_inventory_ids() -> PackedStringArray:
	var out := PackedStringArray()
	if machine_def == null:
		return out
	if machine_def.input_slots > 0:
		out.append(get_input_inventory_id())
	if machine_def.output_slots > 0:
		out.append(get_output_inventory_id())
	return out


func _create_inventories() -> void:
	if machine_def.input_slots > 0:
		world.inventory.server_create_inventory(get_input_inventory_id(), machine_def.input_slots)
	if machine_def.output_slots > 0:
		world.inventory.server_create_inventory(get_output_inventory_id(), machine_def.output_slots)


func _inv(inventory_id: String) -> Inventory:
	return world.inventory.get_inventory(inventory_id)


# --- Power API (PowerService) -----------------------------------------------------------------

## Whether it hangs on the power network at all (a vehicle only while parked).
func links_power() -> bool:
	return true


func get_link_range() -> float:
	return machine_def.link_range if machine_def else 0.0


## Watts produced right now (generators override).
func get_power_output() -> float:
	return 0.0


## Watts wanted right now (0 when idle).
func get_power_demand() -> float:
	if machine_def == null or not _wants_power or machine_def.power >= 0.0:
		return 0.0
	return -machine_def.power


## Server: called before the network is evaluated (update _wants_power, ignite fuel...).
func pre_tick(_delta: float) -> void:
	pass


## Server: whether this machine counts as powered given its network state.
func compute_powered(network_satisfied: bool) -> bool:
	return network_satisfied


## Server: advance simulation. `powered` is already up to date.
func machine_tick(_delta: float) -> void:
	pass


## True where this machine makes air breathable (oxygenators override).
func provides_air_at(_pos: Vector3) -> bool:
	return false


## Dictionary for UI panels: everything a machine screen needs from the replicated state.
func get_info() -> Dictionary:
	return {
		"entity_id": entity_id,
		"name": machine_def.display_name if machine_def else "",
		"behaviour": machine_def.behaviour if machine_def else "",
		"powered": powered, "progress": progress, "status": status_text,
		"fuel_left": fuel_left, "output": output_now, "demand": demand_now,
		"resource_item": resource_item,
		"input_inventory": get_input_inventory_id(), "output_inventory": get_output_inventory_id(),
	}


## One extra button on the machine screen: {"text", "hint", "request" (sent with request_configure),
## "storage_label"}, or {} for none.
func get_panel_action() -> Dictionary:
	return {}


func set_status(text: String) -> void:
	if text != status_text:
		status_text = text


func _work_status(blocked_text: String) -> String:
	if blocked_text != "":
		return blocked_text
	if not powered:
		return "No power"
	return "Working %d%%" % roundi(progress * PERCENT)


# --- Logistics -----------------------------------------------------------------------------------

## Does this machine push items out of its output buffer to neighbours?
func is_transfer_source() -> bool:
	return false


## Inventory id in which this machine would accept `item_id` pushed by `src` ("" = refuses).
func accepts_from(_src: Machine, _item_id: String) -> String:
	return ""


## Inventory id a transfer link may put `item_id` into ("" = refuses). Default: the input buffer
## when it has room (processors, assemblers and generators narrow this to what they can use).
func link_input_for(item_id: String) -> String:
	if machine_def == null or machine_def.input_slots <= 0:
		return ""
	var inv := _inv(get_input_inventory_id())
	return get_input_inventory_id() if inv != null and inv.space_for(item_id) > 0 else ""


## Inventory id a transfer link pulls from ("" = none): the output buffer.
func link_output_id() -> String:
	if machine_def == null or machine_def.output_slots <= 0:
		return ""
	return get_output_inventory_id()


## Server: move `count` of `item_id` from inventory `from_id` to `to_id` (both server inventories).
## Returns how many moved.
func _move_items(from_id: String, to_id: String, item_id: String, count: int) -> int:
	var src := _inv(from_id)
	var dst := _inv(to_id)
	if src == null or dst == null or count <= 0:
		return 0
	var n := mini(count, mini(src.count_of(item_id), dst.space_for(item_id)))
	if n <= 0:
		return 0
	n = src.remove(item_id, n)
	dst.add(item_id, n)
	world.inventory.server_changed(from_id)
	world.inventory.server_changed(to_id)
	return n


func _auto_transfer(delta: float) -> void:
	if not is_transfer_source():
		return
	_transfer_timer += delta
	var interval := world.power.config.transfer_interval
	if _transfer_timer < interval:
		return
	_transfer_timer = 0.0
	var out := _inv(get_output_inventory_id())
	if out == null:
		return
	var range_sq := world.power.config.transfer_range * world.power.config.transfer_range
	for s: Dictionary in out.slots:
		if s.is_empty():
			continue
		var item := str(s["id"])
		var best_inv := ""
		var best_d := INF
		for m: Machine in world.power.get_machines():
			if m == self:
				continue
			var d := global_position.distance_squared_to(m.global_position)
			if d > range_sq or d >= best_d:
				continue
			var target := m.accepts_from(self, item)
			if target != "":
				best_inv = target
				best_d = d
		if best_inv != "":
			var dst := _inv(best_inv)
			if dst != null and out.remove(item, 1) == 1:
				dst.add(item, 1)
				world.inventory.server_changed(out.inventory_id)
				world.inventory.server_changed(best_inv)
			return


# --- Interaction (local client) ------------------------------------------------------------------

func _on_interacted(_player: Player) -> void:
	if world == null or machine_def == null:
		return
	for id: String in get_inventory_ids():
		world.inventory.request_open(id)
	world.request_ui("machine", {"entity_id": entity_id})


## Display name of an item id (the id itself when unknown).
static func item_label(item_id: String) -> String:
	var def := Content.get_item(item_id) if Content.has_item(item_id) else null
	return def.display_name if def != null and def.display_name != "" else item_id
