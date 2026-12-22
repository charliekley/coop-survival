class_name PowerService
extends WorldService
## Power networks and machine simulation. Machines are build pieces whose root script extends
## Machine (game/power/machine.gd). Networks = connected components of machines within link range
## (two machines link when closer than max(a.link_range, b.link_range)).
## The server ticks all machines every physics frame (they keep working while players are elsewhere,
## as long as the world is running); clients only mirror state and draw link visuals.

signal networks_changed

const CONFIG_PATH := "res://data/config/power.tres"
const LINK_MATERIAL := "res://assets/materials/power/link.tres"
const RADIAL_SEGMENTS := 6
## Float slack when batteries cover a shortfall exactly.
const BATTERY_EPSILON := 0.0001

var config: PowerConfig
## Tests set this false and call tick() manually.
var auto_tick: bool = true
## Optional override `func(pos: Vector3, radius: float) -> bool` for thermal vents (tests); default is
## the environment's is_near_vent (MachinePlacement.is_on_vent).
var vent_provider: Callable

var _machines: Array[Machine] = []
## Deployed field shelters among them (asked for shelter by creatures, storms and sound).
var _shelters: Array[FieldShelter] = []
## Array of Array[Machine]; machines sorted by entity id inside, networks sorted by first id.
var _networks: Array = []
var _net_of: Dictionary = {}
var _link_edges: Array = []
var _link_root: Node3D
## Vehicles: seats, motion, rescue (child node "Vehicles"; hooks forwarded from here).
var vehicles: VehicleService
## Recon drones (child node "Drones"; hooks forwarded from here, saved under "drones" of this service).
var drones: DroneService
var _air_registered: bool = false


func _init() -> void:
	config = load(CONFIG_PATH) as PowerConfig
	if config == null:
		config = PowerConfig.new()


func _ready() -> void:
	vehicles = VehicleService.new()
	vehicles.name = "Vehicles"
	vehicles.world = world
	add_child(vehicles)
	drones = DroneService.new()
	drones.name = "Drones"
	drones.world = world
	add_child(drones)


func get_save_key() -> String:
	return "power"


func serialize() -> Dictionary:
	return {"drones": drones.serialize()}


func deserialize(data: Dictionary) -> void:
	var saved: Variant = data.get("drones", {})
	drones.deserialize(saved if saved is Dictionary else {})


func on_peer_ready(info: PlayerInfo) -> void:
	vehicles.on_peer_ready(info)
	drones.on_peer_ready(info)


func on_peer_left(info: PlayerInfo) -> void:
	vehicles.on_peer_left(info)
	drones.on_peer_left(info)


func on_world_configured() -> void:
	vehicles.on_world_configured()
	drones.on_world_configured()
	if not _air_registered:
		_air_registered = true
		world.register_air_provider(_is_oxygenated)
		world.register_shelter_provider(_is_in_field_shelter)


func _exit_tree() -> void:
	if _link_root != null and is_instance_valid(_link_root):
		_link_root.queue_free()


# --- Registry ------------------------------------------------------------------------------------

func register_machine(m: Machine) -> void:
	if _machines.has(m):
		return
	_machines.append(m)
	if m is FieldShelter:
		_shelters.append(m as FieldShelter)
	_machines.sort_custom(func(a: Machine, b: Machine) -> bool: return a.entity_id < b.entity_id)
	_recompute()


func unregister_machine(m: Machine) -> void:
	if not _machines.has(m):
		return
	_machines.erase(m)
	if m is FieldShelter:
		_shelters.erase(m as FieldShelter)
	_recompute()


## All registered machines sorted by entity id.
func get_machines() -> Array[Machine]:
	return _machines


func get_machine(entity_id: int) -> Machine:
	for m: Machine in _machines:
		if m.entity_id == entity_id:
			return m
	return null


func is_powered(m: Machine) -> bool:
	return m != null and m.powered


## {"produced", "consumed", "machines", "satisfied"} for the network containing m.
func get_network_stats(m: Machine) -> Dictionary:
	var stats := {"produced": 0.0, "consumed": 0.0, "machines": 0, "satisfied": false}
	if not _net_of.has(m):
		return stats
	var net: Array = _networks[int(_net_of[m])]
	for n: Machine in net:
		stats["produced"] = float(stats["produced"]) + n.output_now
		stats["consumed"] = float(stats["consumed"]) + n.demand_now
	stats["machines"] = net.size()
	stats["satisfied"] = float(stats["produced"]) > 0.0 and float(stats["produced"]) >= float(stats["consumed"])
	return stats


## Machines in the same network as m (including m).
func get_network_machines(m: Machine) -> Array:
	return _networks[int(_net_of[m])] if _net_of.has(m) else []


func _is_oxygenated(pos: Vector3) -> bool:
	for m: Machine in _machines:
		if m.provides_air_at(pos):
			return true
	return false


func _is_in_field_shelter(pos: Vector3) -> bool:
	for s: FieldShelter in _shelters:
		if s.provides_shelter_at(pos):
			return true
	return false


# --- Configuration (assembler recipe, transfer link ends, sorter filters) ---------------------------

## Local client: ask the server to configure machine `entity_id` (see Machine.validate_settings).
func request_configure(entity_id: int, data: Dictionary) -> void:
	_srv_configure.rpc_id(1, entity_id, data)


@rpc("any_peer", "call_local", "reliable")
func _srv_configure(entity_id: int, data: Dictionary) -> void:
	if not is_server():
		return
	var key := sender_key()
	var player := world.players.get_player_by_key(key) if key != "" else null
	var m := get_machine(entity_id)
	if player == null or m == null:
		return
	if player.global_position.distance_to(m.global_position) > config.configure_range:
		return
	var reason := m.server_configure(key, data)
	if reason != "":
		push_warning("PowerService: configure %d refused: %s" % [entity_id, reason])


# --- Networks ------------------------------------------------------------------------------------

## Rebuild networks and beams (a vehicle parked or left).
func refresh_links() -> void:
	_recompute()


func _recompute() -> void:
	var count := _machines.size()
	var parent: Array[int] = []
	for i in count:
		parent.append(i)
	# The longest link spans at most one neighbouring cell in each horizontal
	# direction. Keep the exact 3D test and original pair order for tied edges.
	var width := 0.01
	var buckets := {}
	var edges: Array = []
	for m in _machines:
		width = maxf(width, m.get_link_range())
	for i in count:
		var pos := _machines[i].global_position
		var bucket := Vector2i(floori(pos.x / width), floori(pos.z / width))
		if not buckets.has(bucket):
			buckets[bucket] = []
		buckets[bucket].append(i)
	var adjacent := {}
	for i in count:
		var a := _machines[i]
		if a is FarmMachine or not a.links_power():
			continue
		var cell := Vector2i(floori(a.global_position.x / width), floori(a.global_position.z / width))
		if not adjacent.has(cell):
			var candidates: Array = []
			for dx in range(-1, 2):
				for dz in range(-1, 2):
					var key := cell + Vector2i(dx, dz)
					if buckets.has(key):
						candidates.append_array(buckets[key])
			candidates.sort()
			adjacent[cell] = candidates
		var nearby: Array = adjacent[cell]
		for j: int in nearby:
			if j <= i or _machines[j] is FarmMachine or not _machines[j].links_power():
				continue
			var b := _machines[j]
			var d := a.global_position.distance_to(b.global_position)
			if d <= maxf(a.get_link_range(), b.get_link_range()):
				edges.append([d, i, j])
	edges.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) < float(y[0]))
	_link_edges.clear()
	for e: Array in edges:
		var ra := _find(parent, int(e[1]))
		var rb := _find(parent, int(e[2]))
		if ra != rb:
			parent[ra] = rb
			_link_edges.append([_machines[int(e[1])], _machines[int(e[2])]])
	var groups: Dictionary = {}
	for i in count:
		var root := _find(parent, i)
		if not groups.has(root):
			groups[root] = []
		(groups[root] as Array).append(_machines[i])
	_networks = groups.values()
	_networks.sort_custom(func(x: Array, y: Array) -> bool:
		return (x[0] as Machine).entity_id < (y[0] as Machine).entity_id)
	_net_of.clear()
	for n in _networks.size():
		for m: Machine in _networks[n]:
			_net_of[m] = n
	_rebuild_links()
	networks_changed.emit()


static func _find(parent: Array[int], i: int) -> int:
	while parent[i] != i:
		parent[i] = parent[parent[i]]
		i = parent[i]
	return i


# --- Simulation (server) ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if auto_tick and world != null and world.is_configured():
		tick(delta)


## Server: advance every machine by `delta` seconds (tests call this directly with big steps).
func tick(delta: float) -> void:
	if not is_server():
		return
	for m: Machine in _machines:
		if m.machine_def != null:
			m.pre_tick(delta)
	for net: Array in _networks:
		var produced := 0.0
		var consumed := 0.0
		var batteries: Array[BatteryMachine] = []
		for m: Machine in net:
			m.output_now = m.get_power_output()
			m.demand_now = m.get_power_demand()
			produced += m.output_now
			consumed += m.demand_now
			if m is BatteryMachine:
				batteries.append(m as BatteryMachine)
		var satisfied := produced > 0.0 and produced >= consumed
		if not batteries.is_empty():
			satisfied = _balance_batteries(batteries, produced, consumed, delta)
		for m: Machine in net:
			m.powered = m.compute_powered(satisfied)
	for m: Machine in _machines:
		if m.machine_def != null:
			m.machine_tick(delta)


## Surplus charges the batteries; a shortfall is covered by them if they can cover all of it.
## Returns whether the network counts as powered.
static func _balance_batteries(batteries: Array[BatteryMachine], produced: float, consumed: float, delta: float) -> bool:
	if produced >= consumed:
		var surplus := produced - consumed
		for b: BatteryMachine in batteries:
			surplus -= b.charge(surplus, delta)
		return produced > 0.0
	var deficit := consumed - produced
	var available := 0.0
	for b: BatteryMachine in batteries:
		available += b.max_discharge(delta)
	if available + BATTERY_EPSILON < deficit:
		return false
	for b: BatteryMachine in batteries:
		var w := minf(b.max_discharge(delta), deficit)
		b.discharge(w, delta)
		deficit -= w
	return true


# --- Visuals (client side, skipped headless) -----------------------------------------------------

func _rebuild_links() -> void:
	if DisplayServer.get_name() == "headless" or world == null:
		return
	if _link_root == null or not is_instance_valid(_link_root):
		_link_root = Node3D.new()
		_link_root.name = "PowerLinks"
		world.entities.add_child(_link_root)
	for c: Node in _link_root.get_children():
		c.queue_free()
	var mat := load(LINK_MATERIAL) as Material
	var up := Vector3.UP * config.link_anchor_height
	# Wiring between factory-installed fixtures runs behind the cabin wall.
	# Only hide the internal beam. Topology and power simulation stay unchanged.
	var internal := world.building.get_pod_fixtures().values()
	for e: Array in _link_edges:
		if internal.has((e[0] as Machine).entity_id) and internal.has((e[1] as Machine).entity_id):
			continue
		var a: Vector3 = (e[0] as Machine).global_position + up
		var b: Vector3 = (e[1] as Machine).global_position + up
		var length := a.distance_to(b)
		if length < 0.01:
			continue
		var cyl := CylinderMesh.new()
		cyl.top_radius = config.link_visual_radius
		cyl.bottom_radius = config.link_visual_radius
		cyl.height = length
		cyl.radial_segments = RADIAL_SEGMENTS
		cyl.rings = 1
		var mi := MeshInstance3D.new()
		mi.mesh = cyl
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var y_axis := (b - a) / length
		var ref := Vector3.RIGHT if absf(y_axis.dot(Vector3.UP)) > 0.99 else Vector3.UP
		var x_axis := y_axis.cross(ref).normalized()
		var z_axis := x_axis.cross(y_axis)
		mi.transform = Transform3D(Basis(x_axis, y_axis, z_axis), (a + b) * 0.5)
		_link_root.add_child(mi)
