class_name Drone
extends Node3D
## One Petrel out of its owner's hands (docs/design/DRONE.md). The pilot's client moves it while somebody
## flies it; the host moves it the rest of the time (coming home, landing, falling). Everybody else follows
## the relayed state. DroneService owns every decision; this node is the body, the pose and the view.

enum State { PILOTED, RETURNING, LANDING, FALLING, GROUNDED }

const EXTRAPOLATE_S := 0.25
const FOLLOW_RATE := 14.0
const SNAP_DISTANCE := 7.0
const LAYER_INTERACTABLE := 8
const PITCH_LIMIT := 1.45
## The camera hangs under the nose, in front of the fans.
const EYE := Vector3(0.0, 0.03, -0.3)
const PICK_SIZE := Vector3(0.9, 0.5, 0.9)

var entity_id: int = 0
var world: World
## Whose drone it is (map, compass, where it goes home to) and who flies it ("" = nobody).
var owner_key: String = ""
var pilot_key: String = ""
var state: int = State.PILOTED
## 0..1. Exact on the host, a few updates a second for the pilot, and right for everybody once it lies still.
var charge: float = 1.0
var heat: float = 0.0
var lamp: bool = false
## It came down by itself: flat, overheated or struck. Recall has to wait.
var failed: bool = false
## Bumped by the host with every correction or change of hands; packets from before it are ignored.
var epoch: int = 0
var motor: DroneMotor
var probe: VehicleProbe
var visual: DroneVisual
## Tests and bots: keep the inputs given to steer() instead of reading the keyboard.
var autopilot: bool = false

var net_pos: Vector3 = Vector3.ZERO
var net_yaw: float = 0.0
var net_pitch: float = 0.0
var net_velocity: Vector3 = Vector3.ZERO
var net_boost: bool = false
## Local pilot: where the camera looks.
var pitch: float = -0.15
## Local pilot: let go, the host has not answered yet.
var released: bool = false

var _net_age: float = 0.0
var _from: Transform3D = Transform3D.IDENTITY
var _to: Transform3D = Transform3D.IDENTITY
var _body: StaticBody3D
var _interactable: Interactable


## Every peer, before it enters the tree (DroneService's spawn function).
func setup(p_world: World, data: Dictionary) -> void:
	world = p_world
	entity_id = int(data["id"])
	name = "D%d" % entity_id
	owner_key = str(data["owner"])
	pilot_key = str(data.get("pilot", ""))
	state = clampi(int(data.get("state", State.GROUNDED)), 0, State.GROUNDED)
	charge = clampf(float(data.get("charge", 1.0)), 0.0, 1.0)
	failed = bool(data.get("failed", false))
	net_pos = data["pos"]
	net_yaw = float(data.get("yaw", 0.0))
	position = net_pos
	rotation.y = net_yaw


func _ready() -> void:
	var service := world.power.drones
	var hull := VehicleTuning.new()
	hull.hull_size = service.config.hull_size
	probe = VehicleProbe.new(world, null, hull)
	motor = DroneMotor.new(service.config, probe)
	_adopt(net_pos, net_yaw)
	_body = StaticBody3D.new()
	_body.name = "Body"
	_body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = PICK_SIZE
	shape.shape = box
	shape.position.y = PICK_SIZE.y * 0.5
	_body.add_child(shape)
	add_child(_body)
	_interactable = Interactable.new()
	_interactable.name = "Interactable"
	_interactable.max_distance = service.config.pick_up_reach
	_interactable.target_id = entity_id
	_interactable.interacted.connect(_on_interacted)
	add_child(_interactable)
	if world.wants_visuals():
		visual = DroneVisual.new()
		visual.setup(self)
		add_child(visual)
	service.register(self)
	refresh()


func _exit_tree() -> void:
	if is_instance_valid(world) and world.power != null and is_instance_valid(world.power.drones):
		world.power.drones.unregister(self)


func _on_interacted(_player: Player) -> void:
	world.power.drones.request_pick_up(entity_id)


## Everyone: the state or its charge changed.
func refresh() -> void:
	if _body == null:
		return
	_body.collision_layer = LAYER_INTERACTABLE if state == State.GROUNDED else 0
	_interactable.prompt = "Pick up %s  (%d%%)" % [world.power.drones.config.display_name, roundi(charge * 100.0)] \
			if state == State.GROUNDED else ""


func is_server() -> bool:
	return world != null and world.is_server()


func in_air() -> bool:
	return state != State.GROUNDED


## The local player flies it: this peer owns the motion.
func is_flown_here() -> bool:
	return state == State.PILOTED and not released and pilot_key != "" and world != null and pilot_key == world.local_player_key()


func owns_motion() -> bool:
	return is_flown_here() or (is_server() and state != State.PILOTED)


func get_velocity() -> Vector3:
	return motor.velocity if motor != null and owns_motion() else net_velocity


func altitude() -> float:
	return global_position.y - probe.terrain_height(global_position.x, global_position.z)


## The pose between the last two physics steps: smooth at any frame rate.
func get_drawn_transform() -> Transform3D:
	return _from.interpolate_with(_to, clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0))


## Where the pilot looks from. Never rolls.
func view_transform() -> Transform3D:
	var pose := get_drawn_transform()
	return Transform3D(Basis(Vector3.UP, motor.yaw) * Basis(Vector3.RIGHT, pitch), pose.origin + Basis(Vector3.UP, motor.yaw) * EYE)


## Direction the camera looks, by the last known state (host: what the pilot sees).
func look_direction() -> Vector3:
	var p := pitch if is_flown_here() else net_pitch
	var y := motor.yaw if is_flown_here() else net_yaw
	return Vector3(-sin(y) * cos(p), sin(p), -cos(y) * cos(p))


## Local pilot: mouse movement in radians.
func turn(yaw_by: float, pitch_by: float) -> void:
	if is_flown_here():
		motor.yaw = wrapf(motor.yaw + yaw_by, -PI, PI)
		pitch = clampf(pitch + pitch_by, -PITCH_LIMIT, PITCH_LIMIT)


## Inputs of the local pilot (x right, y up, z forward). Bots call this with autopilot on.
func steer(direction: Vector3, boosting: bool = false) -> void:
	if motor != null:
		motor.move = direction.limit_length(1.0) if direction.is_finite() else Vector3.ZERO
		motor.boost = boosting


func _read_input() -> void:
	var player := world.get_local_player()
	if player == null or player.is_input_blocked():
		steer(Vector3.ZERO)
		return
	var v := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var lift := float(Input.is_action_pressed("jump")) - float(Input.is_action_pressed("crouch"))
	steer(Vector3(v.x, lift, -v.y), Input.is_action_pressed("sprint"))


func _physics_process(delta: float) -> void:
	if motor == null or world == null or is_queued_for_deletion() or not multiplayer.has_multiplayer_peer():
		return
	_from = _to
	if is_flown_here():
		if not autopilot:
			_read_input()
		motor.wind = world.power.drones.wind_at(motor.position)
		motor.fly(delta)
		_copy_motor()
		net_pitch = pitch
		world.power.drones.local_flown(self, delta)
	elif is_server() and state != State.PILOTED:
		if state != State.GROUNDED:
			world.power.drones.server_fly(self, delta)
			_copy_motor()
	else:
		_follow(delta)
	if _to != global_transform:
		global_transform = _to


func _copy_motor() -> void:
	net_pos = motor.position
	net_yaw = motor.yaw
	net_velocity = motor.velocity
	net_boost = motor.boost
	_net_age = 0.0
	_to = Transform3D(Basis(Vector3.UP, motor.yaw), motor.position)


func _follow(delta: float) -> void:
	_net_age += delta
	var target := Transform3D(Basis(Vector3.UP, net_yaw), net_pos + net_velocity * minf(_net_age, EXTRAPOLATE_S))
	if _to.origin.distance_to(target.origin) > SNAP_DISTANCE:
		_to = target
		_from = target
	elif _net_age <= EXTRAPOLATE_S or _to.origin.distance_squared_to(target.origin) > 0.0001:
		_to = _to.interpolate_with(target, 1.0 - exp(-FOLLOW_RATE * delta))


## A state from whoever moves it (already checked by the host).
func receive_state(pos: Vector3, yaw: float, p_pitch: float, velocity: Vector3, boosting: bool) -> void:
	net_pos = pos
	net_yaw = yaw
	net_pitch = p_pitch
	net_velocity = velocity
	net_boost = boosting
	_net_age = 0.0


## Puts it somewhere at once on this peer.
func jump_to(pos: Vector3, yaw: float) -> void:
	_adopt(pos, yaw)
	global_transform = _to


func _adopt(pos: Vector3, yaw: float) -> void:
	motor.place(pos, yaw)
	net_pos = pos
	net_yaw = yaw
	net_velocity = Vector3.ZERO
	_net_age = 0.0
	_to = Transform3D(Basis(Vector3.UP, yaw), pos)
	_from = _to


## Hands the motion to this peer from the last state it knows.
func take_motion() -> void:
	motor.position = net_pos
	motor.yaw = net_yaw
	motor.velocity = net_velocity
	motor.clear_input()
