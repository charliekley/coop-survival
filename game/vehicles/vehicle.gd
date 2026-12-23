class_name Vehicle
extends BatteryMachine
## A drivable build piece (docs/design/VEHICLES.md). Its `progress` is the battery. Existence, save, refund,
## cargo and network charging come from being a machine piece; seats and motion go through VehicleService.
##
## Motion belongs to the driver's client, or to the host while nobody drives. Everyone else follows the
## relayed state. The scene faces -Z with its origin on the ground between the wheels.

signal seats_changed

const EXTRAPOLATE_S := 0.25
const FOLLOW_RATE := 14.0
const SNAP_DISTANCE := 7.0
const REST_AFTER_S := 0.6
const LEAVE_PATIENCE_S := 2.5
const FULL := 0.995
const CHARGE_STEP := 0.002

@export var tuning: VehicleTuning

## Replicated: hull condition 0..1, headlight, and whether it is parked (linked to power).
var hull: float = 1.0
var headlight: bool = false
var parked: bool = true:
	set(value):
		if parked == value:
			return
		parked = value
		if world != null and not is_server():
			world.power.refresh_links()
## Seat index -> player key ("" = free). Written only through VehicleService (every peer).
var seats: Array[String] = []
var motor: VehicleMotor
var probe: VehicleProbe
## Where Recall brings it back (server, saved).
var dock: Vector3 = Vector3.INF
var dock_yaw: float = 0.0
## Bumped by the host with every correction, so packets sent before it are ignored.
var epoch: int = 0
## Tests and bots: keep the inputs given to drive() instead of reading the keyboard.
var autopilot: bool = false
var visual: VehicleVisual

## Last state received from the owner of the motion.
var net_pos: Vector3 = Vector3.ZERO
var net_yaw: float = 0.0
var net_velocity: Vector3 = Vector3.ZERO
var net_up: Vector3 = Vector3.UP
var net_steer: float = 0.0
var net_boost: bool = false
var _net_age: float = 0.0
var _from: Transform3D = Transform3D.IDENTITY
var _to: Transform3D = Transform3D.IDENTITY
var _still: float = 0.0
var _awake: bool = true
var _leaving: float = -1.0
var _charge: float = 0.0
var _links_stale: bool = false


func _sync_props() -> PackedStringArray:
	var props := SYNC_PROPS.duplicate()
	props.append_array(["hull", "headlight", "parked"])
	return props


func _ready() -> void:
	if tuning == null:
		tuning = VehicleTuning.new()
	if seats.is_empty():
		for i in tuning.seats.size():
			seats.append("")
	super._ready()
	progress = tuning.start_charge
	_charge = progress
	_interactable.prompt = ""
	for part: Node in find_children("*", "Interactable", true, false):
		if part != _interactable:
			_hook_part(part as Interactable)
	if DisplayServer.get_name() != "headless":
		visual = _make_visual()
		visual.setup(self)
		add_child(visual)
	set_process(false)   # the status light of ordinary machines


func _hook_part(part: Interactable) -> void:
	part.interacted.connect(_on_panel_used)


func _make_visual() -> VehicleVisual:
	return VehicleVisual.new()


func _make_interactable() -> Interactable:
	return VehicleSeatInteractable.new()


func on_placed(p_world: World, p_entity_id: int) -> void:
	super.on_placed(p_world, p_entity_id)
	probe = VehicleProbe.new(world, self, tuning)
	motor = VehicleMotor.new(tuning, probe)
	motor.map_margin = world.power.vehicles.config.map_margin
	_adopt(global_transform)
	if is_server() and not dock.is_finite():
		dock = motor.position
		dock_yaw = motor.yaw
	(_interactable as VehicleSeatInteractable).vehicle = self
	world.power.vehicles.register(self)
	if visual != null and world.wants_visuals():
		visual.enter_world()
	elif visual != null:
		visual.queue_free()
		visual = null


func on_removed() -> void:
	if is_server() and world != null:
		world.power.vehicles.server_clear_seats(self)
	super.on_removed()


func _exit_tree() -> void:
	if world != null and is_instance_valid(world) and world.power != null and world.power.vehicles != null:
		world.power.vehicles.unregister(self)
	super._exit_tree()


## Takes a transform as the new pose without moving through what lies between.
func _adopt(xf: Transform3D) -> void:
	var f := -xf.basis.z
	motor.place(xf.origin, atan2(-f.x, -f.z))
	net_pos = motor.position
	net_yaw = motor.yaw
	net_velocity = Vector3.ZERO
	net_up = motor.up
	_net_age = 0.0
	_from = motor.get_transform()
	_to = _from
	global_transform = _to


# --- Save -----------------------------------------------------------------------------------------

func serialize_entity() -> Dictionary:
	return {"progress": _charge, "hull": hull, "dock": Codec.v3(dock) if dock.is_finite() else [], "dock_yaw": dock_yaw}


func deserialize_entity(data: Dictionary) -> void:
	set_charge(float(data.get("progress", tuning.start_charge)))
	hull = clampf(float(data.get("hull", 1.0)), 0.0, 1.0)
	var at := Codec.to_v3(data.get("dock"), Vector3.INF)
	if at.is_finite():
		dock = at
		dock_yaw = float(data.get("dock_yaw", 0.0))
	_awake = true


# --- Seats ----------------------------------------------------------------------------------------

func get_driver() -> String:
	return seats[0] if not seats.is_empty() else ""


func seat_of(key: String) -> int:
	return seats.find(key) if key != "" else -1


func is_occupied() -> bool:
	for k: String in seats:
		if k != "":
			return true
	return false


func free_seat() -> int:
	return seats.find("")


## The local player holds the wheel: this peer owns the motion.
func is_driven_here() -> bool:
	return world != null and get_driver() != "" and get_driver() == world.local_player_key()


func owns_motion() -> bool:
	return is_driven_here() or (is_server() and get_driver() == "")


## Every peer (VehicleService): the seat list changed.
func apply_seats(list: Array[String]) -> void:
	var was_driver := get_driver()
	var was_mine := owns_motion()
	for i in seats.size():
		seats[i] = list[i] if i < list.size() else ""
	if was_driver != get_driver():
		# Whoever takes over continues from the last known state.
		if motor != null and owns_motion() and not was_mine:
			motor.position = net_pos if is_server() else global_position
			motor.yaw = net_yaw
			motor.velocity = net_velocity
			motor.up = net_up
			motor.grounded = false
		if motor != null:
			motor.clear_input()
		autopilot = false
		_leaving = -1.0
		_still = 0.0
		_awake = true
	seats_changed.emit()


## Seat cushion in world space, from the simulated or the drawn pose.
func seat_transform(seat: int, drawn: bool = false) -> Transform3D:
	var i := clampi(seat, 0, tuning.seats.size() - 1)
	var turn := deg_to_rad(tuning.seat_yaws[i]) if i < tuning.seat_yaws.size() else 0.0
	return (get_drawn_transform() if drawn else global_transform) * Transform3D(Basis(Vector3.UP, turn), tuning.seats[i])


## The pose between the last two physics steps: what cameras and models use, smooth at any frame rate.
func get_drawn_transform() -> Transform3D:
	if motor == null:
		return global_transform
	return _from.interpolate_with(_to, clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0))


# --- Driving --------------------------------------------------------------------------------------

## Inputs of the local driver. Bots call this with autopilot on.
func drive(throttle: float, turn: float, boost: bool = false, brake: bool = false) -> void:
	if motor == null:
		return
	motor.throttle = clampf(throttle, -1.0, 1.0) if is_finite(throttle) else 0.0
	motor.turn = clampf(turn, -1.0, 1.0) if is_finite(turn) else 0.0
	motor.boost = boost
	motor.brake = brake


## Local driver: brake to a stop, then ask for the exit.
func request_leave() -> void:
	if not is_driven_here() or get_speed() <= tuning.exit_speed:
		world.power.vehicles.request_leave()
	elif _leaving < 0.0:
		_leaving = 0.0


func is_leaving() -> bool:
	return _leaving >= 0.0


func get_speed() -> float:
	if motor != null and owns_motion():
		return motor.ground_speed()
	return Vector2(net_velocity.x, net_velocity.z).length()


func get_velocity() -> Vector3:
	return motor.velocity if motor != null and owns_motion() else net_velocity


func is_limping() -> bool:
	return progress <= 0.0 or hull <= 0.0


## Metres left at an easy pace.
func get_range() -> float:
	return get_stored() / maxf(tuning.joules_per_metre, 0.01)


func can_move() -> bool:
	return true


## Why the driver cannot set off ("" = nothing holds it).
func hold_reason() -> String:
	return ""


## Nobody aboard keeps it from being parked.
func is_left() -> bool:
	return not is_occupied()


## Vehicles with a cabin: whether a point is inside it.
func is_inside(_pos: Vector3) -> bool:
	return false


## Somebody is inside without a seat.
func has_standing() -> bool:
	return false


## Where to stand up inside (infinite = this one has no inside).
func get_cabin_exit(_seat: int) -> Vector3:
	return Vector3.INF


func get_door_spot() -> Vector3:
	return Vector3.INF


func _read_input() -> void:
	var player := world.get_local_player()
	if player == null or player.is_input_blocked():
		drive(0.0, 0.0, false, true)
		return
	var v := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	drive(-v.y, v.x, Input.is_action_pressed("sprint"), Input.is_action_pressed("jump"))


func _physics_process(delta: float) -> void:
	if motor == null or world == null or not multiplayer.has_multiplayer_peer():
		return
	_from = _to
	if is_driven_here():
		_step_driven(delta)
	elif is_server() and get_driver() == "":
		_step_empty(delta)
	else:
		_follow(delta)
	if _to != global_transform:
		global_transform = _to
	world.building.track_piece(entity_id, _to)


func _step_driven(delta: float) -> void:
	if not autopilot:
		_read_input()
	if _leaving >= 0.0:
		_leaving += delta
		drive(0.0, 0.0, false, true)
		if motor.ground_speed() <= tuning.exit_speed or _leaving > LEAVE_PATIENCE_S:
			_leaving = -1.0
			world.power.vehicles.request_leave()
	if not can_move():
		drive(0.0, 0.0, false, true)
	motor.limp = is_limping()
	motor.step(delta)
	_to = motor.get_transform()
	_copy_motor()
	world.power.vehicles.local_driven(self, delta)


## Host: an empty vehicle rolls out, settles and sleeps.
func _step_empty(delta: float) -> void:
	if not _awake:
		return
	motor.clear_input()
	motor.brake = true
	motor.step(delta)
	_to = motor.get_transform()
	_copy_motor()
	world.power.vehicles.server_rolled(self, delta)
	_still = _still + delta if motor.is_settled() else 0.0
	if _still >= REST_AFTER_S:
		_awake = false
		world.power.vehicles.server_settled(self)


func _copy_motor() -> void:
	net_pos = motor.position
	net_yaw = motor.yaw
	net_velocity = motor.velocity
	net_up = motor.up
	net_steer = motor.steer
	net_boost = motor.boost
	_net_age = 0.0


## Everyone else: chase the relayed state, looking a little ahead along its velocity.
func _follow(delta: float) -> void:
	_net_age += delta
	var ahead := net_pos + net_velocity * minf(_net_age, EXTRAPOLATE_S)
	var target := Transform3D(VehicleMotor.basis_for(net_yaw, net_up), ahead)
	if _to.origin.distance_to(target.origin) > SNAP_DISTANCE:
		_to = target
		_from = target
		return
	if _net_age > EXTRAPOLATE_S and _to.origin.distance_squared_to(target.origin) < 0.0001:
		if _links_stale:
			_links_stale = false
			if parked and not is_server():
				world.power.refresh_links()
		return
	_to = _to.interpolate_with(target, 1.0 - exp(-FOLLOW_RATE * delta))
	_to.origin.y = maxf(_to.origin.y, probe.terrain_height(_to.origin.x, _to.origin.z) - VehicleProbe.GRID_SLACK)


## A state from the owner of the motion (already checked by the host).
func receive_state(pos: Vector3, yaw: float, velocity: Vector3, up: Vector3, steer: float, boosting: bool) -> void:
	net_pos = pos
	net_yaw = yaw
	net_velocity = velocity
	net_up = up
	net_steer = steer
	net_boost = boosting
	_links_stale = true
	_net_age = 0.0


## Puts the vehicle somewhere at once (correction, rescue, recall). Every peer.
func jump_to(pos: Vector3, yaw: float) -> void:
	_adopt(Transform3D(Basis(Vector3.UP, yaw), pos))
	_awake = true
	_still = 0.0
	reset_physics_interpolation()


func shove(velocity: Vector3) -> void:
	if motor == null or not velocity.is_finite():
		return
	motor.velocity += velocity.limit_length(tuning.top_speed)
	wake()


func wake() -> void:
	_awake = true
	_still = 0.0


func is_awake() -> bool:
	return _awake


# --- Battery --------------------------------------------------------------------------------------

func get_max_rate() -> float:
	return tuning.charge_watts if tuning != null else 0.0


func get_link_range() -> float:
	return tuning.link_range if links_power() else 0.0


func links_power() -> bool:
	return parked


func get_stored() -> float:
	return (_charge if is_server() else progress) * get_capacity()


## Server: the exact charge; `progress` replicates it in steps.
func set_charge(share: float) -> void:
	_charge = clampf(share, 0.0, 1.0) if is_finite(share) else 0.0
	progress = 0.0 if _charge <= 0.0 else (1.0 if _charge >= FULL else maxf(CHARGE_STEP, floorf(_charge / CHARGE_STEP) * CHARGE_STEP))


func charge(available_w: float, delta: float) -> float:
	if delta <= 0.0 or not links_power():
		return 0.0
	var w := maxf(0.0, minf(minf(available_w, get_max_rate()), (1.0 - _charge) * get_capacity() / delta))
	set_charge(_charge + w * delta / get_capacity())
	demand_now += w
	return w


func max_discharge(delta: float) -> float:
	if delta <= 0.0 or not links_power():
		return 0.0
	return minf(get_max_rate(), maxf(0.0, _charge - tuning.feed_reserve) * get_capacity() / delta)


func discharge(w: float, delta: float) -> void:
	set_charge(_charge - w * delta / get_capacity())
	output_now += w


func spend(joules: float) -> void:
	set_charge(_charge - maxf(0.0, joules) / get_capacity())


func compute_powered(_network_satisfied: bool) -> bool:
	return progress > 0.0


func get_power_demand() -> float:
	return 0.0


func machine_tick(delta: float) -> void:
	if headlight or is_occupied():
		spend((tuning.light_watts if headlight else 0.0) * delta)
		if _charge <= 0.0 and headlight:
			headlight = false
	if parked and demand_now <= 0.0 and _charge < FULL:
		_sip(delta)
	if hull <= 0.0:
		set_status("Hull failed: limp mode")
	elif progress <= 0.0:
		set_status("Battery flat: limp mode")
	elif demand_now > 0.0:
		set_status("Charging")
	elif not parked:
		set_status("On the move")
	else:
		set_status("Parked")


## Parked without surplus: take a little from banks that can spare it.
func _sip(delta: float) -> void:
	for m: Machine in world.power.get_network_machines(self):
		var bank := m as BatteryMachine
		if bank == null or bank == self or not _may_tap(bank) or bank.progress <= tuning.bank_floor:
			continue
		var w := minf(minf(get_max_rate(), bank.max_discharge(delta)), (1.0 - _charge) * get_capacity() / delta)
		if w > 0.0:
			bank.discharge(w, delta)
			set_charge(_charge + w * delta / get_capacity())
			demand_now = w
			return


func _may_tap(bank: BatteryMachine) -> bool:
	return not (bank is Vehicle) or (bank as Vehicle).tuning.feed_reserve < 1.0


## Whether anything but vehicles is on its network: a base worth calling a dock.
func is_docked() -> bool:
	for m: Machine in world.power.get_network_machines(self):
		if not m is Vehicle:
			return true
	return false


func provides_shelter_at(_pos: Vector3) -> bool:
	return false


# --- Cargo ----------------------------------------------------------------------------------------

func get_cargo_id() -> String:
	return InventoryService.container_inv_id(entity_id)


func get_inventory_ids() -> PackedStringArray:
	return PackedStringArray([get_cargo_id()]) if machine_def != null else PackedStringArray()


func _create_inventories() -> void:
	world.inventory.server_create_inventory(get_cargo_id(), machine_def.output_slots)


func _on_interacted(player: Player) -> void:
	if is_inside(player.global_position):
		return
	world.power.vehicles.request_seat(entity_id)


func _on_panel_used(_player: Player) -> void:
	open_panel()


## Local client: the vehicle screen (cargo, energy, repair, free it).
func open_panel() -> void:
	world.inventory.request_open(get_cargo_id())
	world.request_ui("vehicle", {"entity_id": entity_id})
