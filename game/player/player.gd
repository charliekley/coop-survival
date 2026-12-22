class_name Player
extends CharacterBody3D
## First-person player avatar. The owning peer has authority over movement (client-side
## prediction); everything else (stats, inventory) is server-owned and lives in services.
## OWNER: agent A (player).

signal aim_target_changed(interactable: Interactable)
## Emitted on the local client when the hotbar selection changes.
signal selected_slot_changed(index: int)

## Emitted at stride intervals while walking on the ground (audio hooks it). `surface` comes from the
## floor collider's "surface" meta, default "ground".
signal footstep(surface: String)

const MOUSE_SENS_BASE := 0.0022
const DEFAULT_SURFACE := "ground"
const THRUST_SOUND := "thruster_loop"
## Use animations other players may be sent (ViewmodelProfile.avatar_anim); anything else is dropped.
const USE_ANIM_SWINGS: PackedStringArray = ["strike", "slash", "consume"]
const USE_ANIM_HOLD := "hold"
## Wide-band scanner search: seconds between queries, physics layers (interactable, creature), hits looked
## at, aim point above an object's foot (m), and how strongly it holds on to its current target.
const SCAN_CONE_INTERVAL := 0.12
const SCAN_CONE_MASK := 8 | 16
const SCAN_CONE_MAX_HITS := 24
const SCAN_CONE_LIFT := 0.6
const SCAN_CONE_STICKY := 0.7
## Riding: feet below the cushion for world queries (m), how much of the ground's tilt the view takes, and
## how fast the view slides into the seat.
const SEAT_DROP := 0.5
## Sitting down looks ahead and a little down, over the dash.
const SEAT_PITCH := -0.08
const SEAT_LEAN := 0.6
const SEAT_BLEND_RATE := 4.0

@export var walk_speed: float = 5.0
@export var sprint_speed: float = 8.5
@export var jump_velocity: float = 5.2
## Grace after leaving a ledge, and capacity to queue a press shortly before landing.
@export var coyote_time_s: float = 0.10
@export var jump_buffer_s: float = 0.12
@export var accel: float = 12.0
@export var air_accel: float = 3.0
@export var interact_distance: float = 3.5
@export_group("Crouch")
@export var crouch_speed: float = 2.4
@export var stand_head_height: float = 1.6
@export var crouch_head_height: float = 1.05
@export var stand_collider_height: float = 1.8
@export var crouch_collider_height: float = 1.2
@export var crouch_blend_speed: float = 10.0
@export_group("Stamina")
@export var stamina_max: float = 100.0
@export var stamina_drain_per_s: float = 22.0
## Thruster pack (equipment stat "thrust" = upward acceleration): hold Jump in the air; drains
## stamina like sprinting; vertical speed is capped.
@export var thrust_stat: String = "thrust"
@export var thrust_max_rise_speed: float = 5.0
## Side-grade gear (equipment stats): changes to sprint speed and stamina use, as fractions.
@export var sprint_speed_stat: String = "sprint_speed"
@export var stamina_drain_stat: String = "stamina_drain"
## Held-item stat: change to every movement speed while it is in the hands, as a fraction.
@export var held_speed_stat: String = "held_speed"
## However the gear adds up, speeds never drop below this share of normal.
@export_range(0.1, 1.0) var min_gear_speed: float = 0.5
@export var stamina_regen_per_s: float = 16.0
@export var stamina_regen_delay_s: float = 1.0
## After running dry, sprinting is locked until stamina recovers to this value.
@export var stamina_recover_threshold: float = 25.0
@export_group("Feel")
@export var bob_amplitude: float = 0.035
@export var bob_sway: float = 0.02
@export var bob_blend_speed: float = 8.0
@export var stride_length: float = 2.1
@export var sprint_stride_length: float = 2.9
@export var crouch_stride_length: float = 1.6
@export var min_step_speed: float = 0.8
## Camera widens by this many degrees while sprinting.
@export var sprint_fov_boost: float = 6.0
@export var fov_blend_speed: float = 6.0
## Landing: the view dips by fall speed x this (capped), then recovers.
@export var land_dip_per_speed: float = 0.014
@export var land_dip_max: float = 0.16
@export var land_min_speed: float = 3.0
@export var land_recover_speed: float = 9.0
## Remote players are rendered through a smoothed body that chases the synced position.
@export var remote_smooth_rate: float = 14.0
@export var remote_snap_distance: float = 8.0

var peer_id: int = 1
var player_key: String = ""
var display_name: String = "Player"
## Replicated: head pitch and currently held item (for other players' view).
var head_pitch: float = 0.0
var held_item_id: String = ""
## Replicated (owner -> host -> others): what the right arm is doing with the held item, for the avatar:
## "" idle, "hold" while a tool works, or a swing kind ("strike", "slash", "consume") whose start is
## signalled by `use_pulse` going up. Unknown values are dropped; remote peers also require it to match
## the held item's profile before animating.
var use_anim: String = "":
	set(value):
		use_anim = value if value == "" or value == USE_ANIM_HOLD or USE_ANIM_SWINGS.has(value) else ""
var use_pulse: int = 0
## Local only: selected hotbar index.
var selected_slot: int = 0
## Local only: when true, the player ignores movement/look input (menus open, dead...).
var input_locked: bool = false
## Replicated: flashlight state (F key), so other players see your light.
var flashlight_on: bool = false:
	set(value):
		flashlight_on = value
		if is_node_ready():
			$Head/Flashlight.visible = value
			if _viewmodel != null:
				_viewmodel.set_torch($Head/Flashlight as SpotLight3D, value)

var _grace_left: float = 0.0
var _jump_left: float = 0.0
var _gravity: float = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
var _aim: Interactable = null
var _use_cooldown: float = 0.0
var _world: World
## True while the thruster pack is firing (replicated for the flame and sound).
var thrusting: bool = false
var _thrust_sound: Node
## Local sprint stamina (0..stamina_max), not networked.
var stamina: float = 100.0
var crouching: bool = false
var _exhausted: bool = false
var _regen_wait: float = 0.0
var _head_height: float = 1.6
var _bob: float = 0.0
var _base_fov: float = 0.0
var _sprint_view: bool = false
var _land_dip: float = 0.0
var _was_on_floor: bool = true
var _bob_amount: float = 0.0
var _step_dist: float = 0.0
var _last_loco_pos: Vector3 = Vector3.ZERO
var _loco_speed: float = 0.0
var _smooth_pos: Vector3 = Vector3.ZERO
var _shown_held_id: String = "<unset>"
var _held_mesh: Node3D
var _avatar: AstronautModel
var _avatar_walk: float = 0.0
## Local only: first-person hands holding the item (Viewmodel, under the camera).
var _viewmodel: Viewmodel
## A use whose effect lands when the hands' strike does (pickaxe, knife): seconds left, item, and the
## consume equivalent (food reaches the visor).
var _pending_use: float = -1.0
## Local: speed and stamina multipliers from worn and held gear, refreshed when either changes.
var _sprint_gear: float = 1.0
var _stamina_gear: float = 1.0
var _held_gear: float = 1.0
## Local: what the held scanner can reach (see _apply_held_stats) and the cone search's last answer.
var _holding_scanner: bool = false
var _scan_extra: float = 0.0
var _wild_extra: float = 0.0
var _scan_cone: float = 0.0
var _cone_target: Interactable = null
var _cone_wait: float = 0.0
var _cone_query: PhysicsShapeQueryParameters3D
var _pending_use_item: String = ""
var _pending_consume: float = -1.0
var _pending_consume_slot: int = -1
var _scanning: bool = false
var _vm_config: ViewmodelConfig
## Local: seconds until a swing's use_anim is cleared. Remote: the swing being shown and its progress.
var _use_clear: float = 0.0
var _seen_pulse: int = -1
## Test/bot hook: keeps the hold pose on while set (see announce_use_anim).
var _hold_override: bool = false
var _shown_swing: String = ""
var _shown_swing_t: float = 0.0

## Every peer: the vehicle this player sits in (VehicleService sets it), and the seat.
var vehicle: Vehicle = null
## Local only: the recon drone the player is looking through (null = own eyes).
var drone: Drone = null
var vehicle_seat: int = 0
## Local: view turn relative to the seat (radians) and the chase view.
var _seat_look: float = 0.0
var _chase: bool = false
var _seat_blend: float = 1.0

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var aim_ray: RayCast3D = $Head/AimRay
@onready var _normal_reach: Vector3 = aim_ray.target_position
@onready var name_tag: Label3D = $Body/NameTag
@onready var body_mesh: Node3D = $Body
@onready var hand: Node3D = $Body/Hand
@onready var collision: CollisionShape3D = $Collision


func _ready() -> void:
	_world = World.of(self)
	name_tag.text = display_name
	stamina = stamina_max
	_head_height = stand_head_height
	if collision.shape is CapsuleShape3D:
		collision.shape = (collision.shape as CapsuleShape3D).duplicate()
	_last_loco_pos = global_position
	_smooth_pos = global_position
	if is_local():
		# Test sessions have no visuals: leave the camera off so nothing 3D is rendered.
		camera.current = not _is_headless()
		body_mesh.visible = false
		name_tag.visible = false
		if not _is_headless():
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if _world and _world.inventory:
			_world.inventory.inventory_changed.connect(_on_inventory_changed)
			refresh_gear()
		_viewmodel = Viewmodel.new()
		camera.add_child(_viewmodel)
		_viewmodel.set_torch($Head/Flashlight as SpotLight3D, flashlight_on)
		if _world and _world.players:
			_viewmodel.set_suit_color(SuitPalette.color(_world.players.get_suit_color(player_key)))
			_world.players.suit_color_changed.connect(_on_suit_color_changed)
		if _world and _world.unlocks:
			_world.unlocks.scan_progress.connect(func(_id: String, fraction: float) -> void:
				_scanning = fraction >= 0.0
				_viewmodel.set_scan_level(fraction))
		selected_slot_changed.connect(func(_i: int) -> void: _refresh_held_item())
		_refresh_held_item(true)
	else:
		camera.current = false
		set_physics_process(false)
		body_mesh.top_level = true
		body_mesh.global_position = global_position
		body_mesh.global_rotation = Vector3(0.0, rotation.y, 0.0)
		if not _is_headless():
			_avatar = AstronautModel.new()
			_avatar.name = "Astronaut"
			_avatar.setup(player_key, _world.players.get_suit_color(player_key) if _world and _world.players else SuitPalette.DEFAULT_ID)
			body_mesh.add_child(_avatar)
			if _world and _world.players:
				_world.players.suit_color_changed.connect(_on_suit_color_changed)


func _on_suit_color_changed(key: String, color_id: String) -> void:
	if key != player_key:
		return
	if _avatar != null:
		_avatar.set_suit_color(color_id)
	if _viewmodel != null:
		_viewmodel.set_suit_color(SuitPalette.color(color_id))


## The local player's first-person hands (null on other players).
func get_viewmodel() -> Viewmodel:
	return _viewmodel


## The avatar other players see (null on the local player and headless).
func get_avatar() -> AstronautModel:
	return _avatar


func is_local() -> bool:
	return multiplayer.has_multiplayer_peer() and is_multiplayer_authority()


func get_world() -> World:
	return World.of(self)


func _is_headless() -> bool:
	return not _world.wants_visuals() if _world != null else DisplayServer.get_name() == "headless"


func is_input_blocked() -> bool:
	return input_locked or (_world != null and _world.survival != null and _world.survival.is_dead(player_key))


## Turns the body and tilts the head by a mouse motion (pixels), honouring sensitivity and Invert Y.
func apply_look(relative: Vector2) -> void:
	var sens := MOUSE_SENS_BASE * float(Settings.get_value("mouse_sensitivity", 1.0))
	if is_remote():
		drone.turn(-relative.x * sens, (relative.y if bool(Settings.get_value("invert_y", false)) else -relative.y) * sens)
		return
	if is_riding():
		var most := deg_to_rad(vehicle.tuning.look_yaw_limit)
		_seat_look = wrapf(_seat_look - relative.x * sens, -PI, PI) if _chase else clampf(_seat_look - relative.x * sens, -most, most)
	else:
		rotate_y(-relative.x * sens)
	var pitch_sign := -1.0 if bool(Settings.get_value("invert_y", false)) else 1.0
	head_pitch = clampf(head_pitch - relative.y * sens * pitch_sign, deg_to_rad(-89), deg_to_rad(89))
	head.rotation.x = head_pitch
	if _viewmodel != null:
		_viewmodel.add_look(relative)


func _unhandled_input(event: InputEvent) -> void:
	if not is_local() or is_input_blocked():
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		apply_look((event as InputEventMouseMotion).relative)
	elif is_riding() and _riding_input(event):
		return
	elif is_remote():
		_remote_input(event)
		return
	elif event.is_action_pressed("interact") and _aim:
		if _viewmodel != null:
			var subject := _aim.get_parent()
			if subject is StorageMachine:
				_viewmodel.gesture("crate")
			elif subject is ItemPickup or subject is GrowbedMachine:
				_viewmodel.gesture("gather")
			elif subject is Machine:
				_viewmodel.gesture("tap")
		_aim.interact(self)
	elif event.is_action_pressed("consume") and _world and _world.inventory:
		consume_selected()
	elif event.is_action_pressed("flashlight"):
		flashlight_on = not flashlight_on
	elif event.is_action_pressed("ping") and _world and _world.players:
		var at := ping_target()
		if at.is_finite():
			_world.players.request_ping(at)
	elif event.is_action_pressed("rotate_piece") and DroneCharge.is_drone(held_item_id):
		_world.power.drones.request_swap_cell(selected_slot)
	elif event.is_action_pressed("drop_item") and _world and _world.inventory:
		_world.inventory.request_drop(InventoryService.player_inv_id(player_key), selected_slot, 1)
	for i in 8:
		if event.is_action_pressed("hotbar_%d" % (i + 1)):
			select_slot(i)
	if event.is_action_pressed("hotbar_next"):
		select_slot((selected_slot + 1) % 8)
	elif event.is_action_pressed("hotbar_prev"):
		select_slot((selected_slot + 7) % 8)


## Where the crosshair points, up to the ping range (Vector3.INF = nothing hit).
func ping_target() -> Vector3:
	if camera == null or not is_inside_tree():
		return Vector3.INF
	var from := camera.global_position
	var range_m := _world.players.ping_max_distance if _world != null and _world.players != null else 0.0
	var q := PhysicsRayQueryParameters3D.create(from, from - camera.global_transform.basis.z * range_m)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit["position"] if not hit.is_empty() else Vector3.INF


func select_slot(index: int) -> void:
	selected_slot = index
	selected_slot_changed.emit(index)


func _physics_process(delta: float) -> void:
	if not is_local():
		return
	var input_dir := Vector2.ZERO
	var wants_jump := false
	var sprinting := false
	var wants_crouch := false
	var wants_thrust := false
	if is_riding():
		_ride(delta)
		return
	if is_remote():
		# The body stands where it was left: it still falls, breathes and gets hurt.
		move_with_input(Vector2.ZERO, false, false, delta)
		return
	var blocked := is_input_blocked()
	if not blocked:
		input_dir = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		wants_jump = Input.is_action_just_pressed("jump")
		wants_thrust = Input.is_action_pressed("jump")
		sprinting = Input.is_action_pressed("sprint")
		wants_crouch = Input.is_action_pressed("crouch")
	if blocked:
		_jump_left = 0.0
	move_with_input(input_dir, wants_jump, sprinting, delta, wants_crouch, wants_thrust)
	_update_aim()
	_update_pending(delta)
	_update_use(delta)
	_update_use_anim(delta)


## Movement step, separated from input so bots/tests can drive the player.
func move_with_input(input_dir: Vector2, wants_jump: bool, sprinting: bool, delta: float, wants_crouch: bool = false,
		wants_thrust: bool = false) -> void:
	_update_crouch(wants_crouch)
	var moving := input_dir.length_squared() > 0.01
	var sprint_now := sprinting and moving and not crouching and not _exhausted and stamina > 0.0
	var jump_now := _take_jump(is_on_floor(), wants_jump, delta)
	var thrust := get_thrust() if not jump_now and wants_thrust and not is_on_floor() and not _exhausted and stamina > 0.0 else 0.0
	thrusting = thrust > 0.0
	_update_stamina(sprint_now or thrusting, delta)
	if jump_now:
		velocity.y = jump_velocity
	elif not is_on_floor():
		velocity.y -= _gravity * delta
		if thrusting and velocity.y < thrust_max_rise_speed:
			velocity.y = minf(velocity.y + thrust * delta, thrust_max_rise_speed)
	var dir := (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	var speed := crouch_speed if crouching else (maxf(walk_speed, sprint_speed * _sprint_gear) if sprint_now else walk_speed)
	speed *= _held_gear
	var a := accel if is_on_floor() else air_accel
	velocity.x = lerpf(velocity.x, dir.x * speed, clampf(a * delta, 0.0, 1.0))
	velocity.z = lerpf(velocity.z, dir.z * speed, clampf(a * delta, 0.0, 1.0))
	var fall_speed := -velocity.y
	move_and_slide()
	var on_floor := is_on_floor()
	if on_floor and not _was_on_floor and fall_speed > land_min_speed:
		_land_dip = minf(land_dip_max, fall_speed * land_dip_per_speed)
	_was_on_floor = on_floor
	_sprint_view = sprint_now and on_floor
	# Safety net: never fall through the world.
	if global_position.y < -200.0:
		var w := get_world()
		if w:
			global_position = w.environment.get_spawn_point()
			velocity = Vector3.ZERO


## A jump consumes both windows, so tapping twice in midair never gives a second jump.
func _take_jump(grounded: bool, pressed: bool, delta: float) -> bool:
	_grace_left = coyote_time_s if grounded else maxf(0.0, _grace_left - delta)
	_jump_left = jump_buffer_s if pressed else maxf(0.0, _jump_left - delta)
	if crouching:
		_jump_left = 0.0
		return false
	if (pressed or _jump_left > 0.0) and (grounded or _grace_left > 0.0):
		_grace_left = 0.0
		_jump_left = 0.0
		return true
	return false


## Upward acceleration from equipped gear (0 without a thruster pack).
func get_land_dip() -> float:
	return _land_dip


func get_thrust() -> float:
	if _world == null or _world.inventory == null:
		return 0.0
	return _world.inventory.get_equipment_stat(player_key, thrust_stat)


func _update_stamina(sprint_now: bool, delta: float) -> void:
	if sprint_now:
		stamina = maxf(0.0, stamina - stamina_drain_per_s * _stamina_gear * delta)
		_regen_wait = stamina_regen_delay_s
		if stamina <= 0.0:
			_exhausted = true
	else:
		_regen_wait = maxf(0.0, _regen_wait - delta)
		if _regen_wait <= 0.0:
			stamina = minf(stamina_max, stamina + stamina_regen_per_s * delta)
	if _exhausted and stamina >= stamina_recover_threshold:
		_exhausted = false


func _update_crouch(wants_crouch: bool) -> void:
	if wants_crouch == crouching:
		return
	if wants_crouch or _can_stand():
		crouching = wants_crouch
		var h := crouch_collider_height if crouching else stand_collider_height
		var cap := collision.shape as CapsuleShape3D
		if cap:
			cap.height = h
		collision.position.y = h * 0.5


func _can_stand() -> bool:
	var extra := stand_collider_height - crouch_collider_height
	return not test_move(global_transform, Vector3.UP * extra)


func _update_aim() -> void:
	var target: Interactable = null
	if aim_ray.is_colliding():
		target = Interactable.find_for(aim_ray.get_collider())
		if target and aim_ray.get_collision_point().distance_to(aim_ray.global_position) > _aim_reach(target):
			target = null
	if _scan_cone > 0.0:
		target = _widen_aim(target)
	if target != _aim:
		_aim = target
		aim_target_changed.emit(_aim)


## How far away `target` may be with the held item: scanners read wildlife from afar, and some read
## wreckage from further than an arm's length.
func _aim_reach(target: Interactable) -> float:
	if not _holding_scanner:
		return target.max_distance
	if target.get_parent() is Creature:
		return UnlockService.WILD_RANGE + _wild_extra
	var reach := minf(target.max_distance, _normal_reach.length())
	return reach + _scan_extra if Scannable.find_for(target.get_parent()) != null else reach


## A wide-band scanner needs no exact aim: with nothing new under the crosshair it takes the unscanned
## thing nearest the middle of its cone, and stays on it while it is still in view. Queried a few times
## a second and only while such a scanner is in the hands.
func _widen_aim(direct: Interactable) -> Interactable:
	if direct != null:
		# Doors, machines and crates under the crosshair keep working as usual.
		var subject := Scannable.find_for(direct.get_parent())
		if subject == null or _is_unscanned(subject):
			_cone_target = null
			return direct
	_cone_wait -= get_physics_process_delta_time()
	if _cone_wait <= 0.0:
		_cone_wait = SCAN_CONE_INTERVAL
		_cone_target = _find_in_cone()
	return _cone_target if is_instance_valid(_cone_target) else direct


func _find_in_cone() -> Interactable:
	var from := aim_ray.global_position
	var dir := -aim_ray.global_basis.z
	var reach := aim_ray.target_position.length()
	if _cone_query == null:
		_cone_query = PhysicsShapeQueryParameters3D.new()
		_cone_query.shape = SphereShape3D.new()
		_cone_query.collision_mask = SCAN_CONE_MASK
	(_cone_query.shape as SphereShape3D).radius = reach * 0.5
	_cone_query.transform = Transform3D(Basis.IDENTITY, from + dir * reach * 0.5)
	var space := get_world_3d().direct_space_state
	var best: Interactable = null
	var best_angle := deg_to_rad(_scan_cone)
	for hit: Dictionary in space.intersect_shape(_cone_query, SCAN_CONE_MAX_HITS):
		var body := hit["collider"] as Node3D
		var found := Interactable.find_for(body) if body != null else null
		if found == null or not _is_unscanned(Scannable.find_for(found.get_parent())):
			continue
		var to := body.global_position + Vector3.UP * SCAN_CONE_LIFT - from
		if to.length() > _aim_reach(found):
			continue
		var angle := dir.angle_to(to)
		if found == _cone_target:
			angle *= SCAN_CONE_STICKY
		if angle >= best_angle:
			continue
		var sight := PhysicsRayQueryParameters3D.create(from, from + to, aim_ray.collision_mask, [get_rid()])
		var block := space.intersect_ray(sight)
		if not block.is_empty() and Interactable.find_for(block["collider"]) != found:
			continue
		best = found
		best_angle = angle
	return best


func _is_unscanned(subject: Scannable) -> bool:
	return subject != null and _world != null and _world.unlocks != null \
			and not _world.unlocks.has_scanned_instance(player_key, UnlockService.record_key(subject.scannable_id, subject.instance_key))


func _update_use(delta: float) -> void:
	_use_cooldown = maxf(0.0, _use_cooldown - delta)
	if is_input_blocked() or not Input.is_action_pressed("primary") or _use_cooldown > 0.0:
		return
	# The build placer owns the primary button while placing.
	if _world and _world.building and _world.building.is_placing():
		return
	use_primary()


## Use the held item on whatever we aim at. The first-person hands play the item's use motion; a
## swung tool's effect lands when its strike does (after the profile's hit delay), otherwise at once.
## Returns true if something is aimed at (and receives the use now or when the strike lands).
func use_primary() -> bool:
	var item_def: ItemDef = Content.get_item(held_item_id)
	_use_cooldown = item_def.use_interval if item_def else 0.5
	if item_def != null and item_def.deploys != "":
		if _world != null and _world.building != null:
			_world.building.begin_placement(item_def.deploys)
		return false
	if item_def != null and item_def.tool_kind == DroneService.TOOL_KIND:
		_world.power.drones.request_launch(selected_slot)
		return false
	# The scan controller owns scannables. Firing the ordinary use action as well
	# would harvest a one-hit relic before the scanner could finish.
	if item_def != null and item_def.tool_kind == "scanner" and _aim != null and Scannable.find_for(_aim.get_parent()) != null:
		return true
	var delay := _viewmodel.play_use() if _viewmodel != null else 0.0
	if _viewmodel != null and _viewmodel.is_using():
		_announce_swing(_use_profile())
	if delay > 0.0:
		_pending_use = delay
		_pending_use_item = held_item_id
		return _aim != null
	return _apply_use(held_item_id)


func _apply_use(item_id: String) -> bool:
	if _aim:
		var node := _aim.get_parent() as ResourceNode
		if node != null and node.def != null and node.def.tool_kind == "" and _viewmodel != null:
			_viewmodel.gesture("gather")
		_aim.use(self, item_id)
		return true
	return false


## Eat/drink/use the selected hotbar item. The hands bring it to the visor first; the request goes to
## the server when it gets there.
func consume_selected() -> void:
	var delay := _viewmodel.play_consume() if _viewmodel != null else 0.0
	if _viewmodel != null and _viewmodel.is_using():
		_announce_swing(_use_profile())
	if delay > 0.0:
		_pending_consume = delay
		_pending_consume_slot = selected_slot
	elif _world and _world.inventory:
		_world.inventory.request_consume(selected_slot)


## The viewmodel profile of the held item (also resolves for other players' avatars).
func _use_profile() -> ViewmodelProfile:
	if _vm_config == null:
		_vm_config = ViewmodelConfig.load_default()
	return _vm_config.resolve(Content.get_item(held_item_id) if held_item_id != "" else null)


## Local: tells the other peers a swing started (the replicated pulse), if the profile shows one.
func _announce_swing(profile: ViewmodelProfile) -> void:
	if profile == null or not USE_ANIM_SWINGS.has(profile.avatar_anim):
		return
	use_anim = profile.avatar_anim
	use_pulse += 1
	_use_clear = profile.use_time


## Local: keeps `use_anim` in step with the hands: clears a finished swing, shows "hold" while a
## hold tool is held down, working or placing.
func _update_use_anim(delta: float) -> void:
	if _use_clear > 0.0:
		_use_clear -= delta
		if _use_clear <= 0.0 and USE_ANIM_SWINGS.has(use_anim):
			use_anim = ""
		return
	var profile := _use_profile()
	var want_hold := profile != null and profile.avatar_anim == USE_ANIM_HOLD and (_hold_override or (not is_input_blocked() \
		and _viewmodel != null and ((profile.hold_on_primary and (_viewmodel.primary_held or _scanning)) \
			or (profile.hold_when_placing and _viewmodel.placing))))
	var wanted := USE_ANIM_HOLD if want_hold else ""
	if use_anim != wanted and not USE_ANIM_SWINGS.has(use_anim):
		use_anim = wanted


## Test/bot hook: show a use animation as if the hands did it ("hold" or "" to set the held state, a
## swing kind to start a swing). Needs the matching held item, like a real use.
func announce_use_anim(kind: String) -> void:
	var profile := _use_profile()
	if kind == "" or kind == USE_ANIM_HOLD:
		_use_clear = 0.0
		_hold_override = kind == USE_ANIM_HOLD
		use_anim = kind if profile != null and profile.avatar_anim == kind else ""
	elif profile != null and profile.avatar_anim == kind:
		_announce_swing(profile)


## Remote: the use animation currently shown on this player's avatar ("" = none).
func get_shown_use() -> String:
	if _shown_swing != "":
		return _shown_swing
	return USE_ANIM_HOLD if use_anim == USE_ANIM_HOLD and _use_matches_item(USE_ANIM_HOLD) else ""


func _use_matches_item(kind: String) -> bool:
	var profile := _use_profile()
	return profile != null and profile.avatar_anim == kind


## Remote: starts a swing when the pulse goes up (and fits the held item), advances it, feeds the avatar.
func _update_remote_use(delta: float) -> void:
	if _seen_pulse < 0:
		_seen_pulse = use_pulse
	elif use_pulse != _seen_pulse:
		_seen_pulse = use_pulse
		if USE_ANIM_SWINGS.has(use_anim) and _use_matches_item(use_anim):
			_shown_swing = use_anim
			_shown_swing_t = 0.0
	if _shown_swing != "":
		_shown_swing_t += delta / maxf(_use_profile().use_time, 0.05)
		if _shown_swing_t >= 1.0:
			_shown_swing = ""
	if _avatar != null:
		var kind := get_shown_use()
		_avatar.set_use(kind, _shown_swing_t if _shown_swing != "" else 0.0, delta)


## True while a strike or a bite is on its way (its effect not yet applied).
func has_pending_use() -> bool:
	return _pending_use >= 0.0 or _pending_consume >= 0.0


func _update_pending(delta: float) -> void:
	if _pending_use >= 0.0:
		_pending_use -= delta
		if _pending_use < 0.0 and _pending_use_item == held_item_id and not is_input_blocked():
			_apply_use(_pending_use_item)
	if _pending_consume >= 0.0:
		_pending_consume -= delta
		if _pending_consume < 0.0 and _world and _world.inventory and not is_input_blocked():
			_world.inventory.request_consume(_pending_consume_slot)


func get_aim_target() -> Interactable:
	return _aim


## World-space aim ray (origin, direction) from the camera (from the body while flying a drone: hands stay there).
func get_aim_origin() -> Vector3:
	return camera.global_position if not is_remote() else head.global_position


func get_aim_direction() -> Vector3:
	return -(camera.global_basis.z if not is_remote() else head.global_basis.z)


## Server -> owning peer: move the player (respawn, teleport). "any_peer" because the node's
## authority is the owning client, so we check by hand that the server sent it.
@rpc("any_peer", "call_local", "reliable")
func teleport(pos: Vector3) -> void:
	if multiplayer.get_remote_sender_id() > 1:
		return
	if vehicle != null:
		stand_up(pos)
	global_position = pos
	velocity = Vector3.ZERO
	_grace_left = 0.0
	_jump_left = 0.0
	_last_loco_pos = pos
	_step_dist = 0.0
	_land_dip = 0.0


func _process(delta: float) -> void:
	if is_riding():
		_process_riding(delta)
		return
	if not is_local():
		head.rotation.x = head_pitch
		_smooth_remote(delta)
		_update_remote_use(delta)
	_update_locomotion(delta)
	_update_thrust_sound()
	if DroneCharge.base_id(held_item_id) != _shown_held_id:
		_rebuild_held_mesh()
	if is_remote():
		_process_remote(delta)


# --- Flying a drone (docs/design/DRONE.md) ----------------------------------------------------------

## Local: the player looks through a recon drone and flies it; the body stands still.
func is_remote() -> bool:
	return drone != null and is_instance_valid(drone)


## Local, from DroneService. The one camera moves out to the drone, so everything that follows the camera
## (grass, weather, sounds) follows it; it stays this player's camera, so losing the drone cannot lose it.
func enter_remote(d: Drone) -> void:
	drone = d
	thrusting = false
	_pending_use = -1.0
	_pending_consume = -1.0
	if _aim != null:
		_aim = null
		aim_target_changed.emit(null)
	if _world != null and _world.building != null and _world.building.is_placing():
		_world.building.cancel_placement()
	d.pitch = clampf(head_pitch, -0.6, 0.2)
	_set_chase(true)
	if _avatar != null:
		_avatar.set_seated(false)
	if _viewmodel != null:
		_viewmodel.visible = false
	_process_remote(0.0)


## Local: back in the own body at once.
func leave_remote() -> void:
	if drone == null:
		return
	drone = null
	_set_chase(false)
	camera.fov = float(Settings.get_value("fov", camera.fov))
	if _viewmodel != null:
		_viewmodel.visible = _viewmodel.item_def != null


## Where the world is seen from: the drone while flying one, the body otherwise.
func view_position() -> Vector3:
	return drone.global_position if is_remote() else global_position


func view_yaw() -> float:
	return drone.motor.yaw if is_remote() else rotation.y


func _remote_input(event: InputEvent) -> void:
	if event.is_action_pressed("interact"):
		_world.power.drones.request_release()
	elif event.is_action_pressed("flashlight"):
		_world.power.drones.request_lamp()
	elif event.is_action_pressed("ping"):
		var at := ping_target()
		if at.is_finite():
			_world.players.request_ping(at)


func _process_remote(delta: float) -> void:
	body_mesh.global_transform = Transform3D(Basis(Vector3.UP, rotation.y), global_position)
	if _viewmodel != null:
		_viewmodel.visible = false
	camera.global_transform = drone.view_transform()
	_base_fov = float(Settings.get_value("fov", camera.fov))
	var fast := bool(Settings.get_value("camera_motion", true)) and drone.motor.boost
	camera.fov = lerpf(camera.fov, _base_fov + (sprint_fov_boost if fast else 0.0), 1.0 - exp(-fov_blend_speed * delta))


# --- Riding (docs/design/VEHICLES.md) --------------------------------------------------------------

func is_riding() -> bool:
	return vehicle != null and is_instance_valid(vehicle)


func is_chase_view() -> bool:
	return _chase and is_riding()


## Every peer, from VehicleService: take a seat. The body follows the seat and stops colliding.
func sit_in(v: Vehicle, seat: int) -> void:
	var fresh := vehicle != v
	vehicle = v
	vehicle_seat = seat
	velocity = Vector3.ZERO
	collision.disabled = true
	if _avatar != null:
		_avatar.set_seated(true)
	if not fresh or not is_local():
		return
	_seat_look = 0.0
	head_pitch = minf(head_pitch, SEAT_PITCH)
	_seat_blend = 0.0
	thrusting = false
	_pending_use = -1.0
	if flashlight_on:
		flashlight_on = false
	if _aim != null:
		_aim = null
		aim_target_changed.emit(null)


## Every peer: leave the seat with the feet at `at`.
func stand_up(at: Vector3) -> void:
	var facing := rotation.y
	vehicle = null
	collision.disabled = false
	velocity = Vector3.ZERO
	if at.is_finite():
		global_position = at
	rotation = Vector3(0.0, facing, 0.0)
	_last_loco_pos = global_position
	_smooth_pos = global_position
	_step_dist = 0.0
	head.basis = Basis(Vector3.RIGHT, head_pitch)
	if _avatar != null:
		_avatar.set_seated(false)
	if is_local():
		_set_chase(false)
		if _viewmodel != null:
			_viewmodel.visible = true


## Local: keys that mean something else in a seat. True when the event was used.
func _riding_input(event: InputEvent) -> bool:
	if event.is_action_pressed("interact"):
		vehicle.request_leave()
	elif event.is_action_pressed("flashlight"):
		_world.power.vehicles.request_action(vehicle.entity_id, VehicleService.ACTION_LIGHT)
	elif event.is_action_pressed("secondary"):
		_set_chase(not _chase)
	elif event.is_action_pressed("rotate_piece"):
		vehicle.open_panel()
	elif event.is_action_pressed("drop_item"):
		pass
	else:
		return false
	return true


func _set_chase(on: bool) -> void:
	_chase = on
	camera.top_level = on
	if not on:
		camera.transform = Transform3D.IDENTITY
	elif _avatar == null and not _is_headless():
		_avatar = AstronautModel.new()
		_avatar.name = "Astronaut"
		_avatar.setup(player_key, _world.players.get_suit_color(player_key))
		_avatar.set_seated(true)
		body_mesh.add_child(_avatar)
	if is_local():
		body_mesh.visible = on
		body_mesh.top_level = on
		if not on:
			body_mesh.transform = Transform3D.IDENTITY


## Local physics step in a seat: only the position others and the host see matters here.
func _ride(delta: float) -> void:
	velocity = Vector3.ZERO
	_place_in_seat(vehicle.seat_transform(vehicle_seat))
	_update_stamina(false, delta)
	_update_pending(delta)


## The body stands so that its middle is on the cushion; world queries (air, creatures) use it.
func _place_in_seat(seat: Transform3D) -> void:
	global_position = seat.origin - Vector3.UP * SEAT_DROP
	if is_local():
		rotation = Vector3(0.0, wrapf(seat.basis.get_euler().y + _seat_look, -PI, PI), 0.0)


func _process_riding(delta: float) -> void:
	var seat := vehicle.seat_transform(vehicle_seat, true)
	_smooth_pos = seat.origin
	_last_loco_pos = seat.origin
	if _avatar != null:
		body_mesh.global_transform = seat.translated_local(Vector3.DOWN * AstronautModel.SEAT_HEIGHT)
		_avatar.animate(0.0, 0.0, head_pitch)
	if DroneCharge.base_id(held_item_id) != _shown_held_id:
		_rebuild_held_mesh()
	if not is_local():
		return
	_place_in_seat(seat)
	var motion := bool(Settings.get_value("camera_motion", true))
	# The horizon stays level with Camera motion off; with it on the view leans a little with the ground.
	var lean := Quaternion(Vector3.UP, seat.basis.y.normalized())
	var tilt := Basis(Quaternion.IDENTITY.slerp(lean, SEAT_LEAN if motion else 0.0))
	_seat_blend = minf(1.0, _seat_blend + delta * SEAT_BLEND_RATE)
	var eye := seat.origin + seat.basis.y * vehicle.tuning.eye_height
	head.global_transform = Transform3D(tilt * Basis(Vector3.UP, rotation.y) * Basis(Vector3.RIGHT, head_pitch),
		eye if _seat_blend >= 1.0 else head.global_position.lerp(eye, _seat_blend))
	if _viewmodel != null:
		_viewmodel.visible = false
	if _chase:
		_place_chase_camera()
	_base_fov = float(Settings.get_value("fov", camera.fov))
	var fast := motion and vehicle.net_boost and vehicle.get_speed() > vehicle.tuning.top_speed
	camera.fov = lerpf(camera.fov, _base_fov + (sprint_fov_boost if fast else 0.0), 1.0 - exp(-fov_blend_speed * delta))


## Behind and above the vehicle, turned by the mouse, pulled in by whatever stands in between.
func _place_chase_camera() -> void:
	var pose := vehicle.get_drawn_transform()
	var pivot := pose.origin + Vector3.UP * vehicle.tuning.chase_offset.y
	var turn := Basis(Vector3.UP, rotation.y) * Basis(Vector3.RIGHT, clampf(head_pitch - 0.12, -1.2, 0.5))
	var wanted := pivot + turn * Vector3(0.0, 0.0, vehicle.tuning.chase_offset.z)
	var q := PhysicsRayQueryParameters3D.create(pivot, wanted, 5)
	q.exclude = [vehicle.get_rid(), get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		wanted = (hit["position"] as Vector3).lerp(pivot, 0.12)
	wanted.y = maxf(wanted.y, _world.get_height(wanted.x, wanted.z) + 0.35)
	camera.global_transform = Transform3D(turn, wanted)


func _smooth_remote(delta: float) -> void:
	var t := 1.0 - exp(-remote_smooth_rate * delta)
	if _smooth_pos.distance_squared_to(global_position) > remote_snap_distance * remote_snap_distance:
		_smooth_pos = global_position
		_last_loco_pos = global_position
		body_mesh.global_rotation.y = rotation.y
	else:
		_smooth_pos = _smooth_pos.lerp(global_position, t)
	body_mesh.global_position = _smooth_pos
	body_mesh.global_rotation = Vector3(0.0, lerp_angle(body_mesh.global_rotation.y, rotation.y, t), 0.0)


## Head height, bob and footsteps, from the actually travelled distance (works for remote players too).
## Looping thruster roar while the pack fires (local and remote players; no-op headless).
func _update_thrust_sound() -> void:
	if thrusting and _thrust_sound == null:
		_thrust_sound = Sfx.play_3d(self, THRUST_SOUND, global_position)
	elif not thrusting and _thrust_sound != null:
		Sfx.stop(_thrust_sound)
		_thrust_sound = null


func _update_locomotion(delta: float) -> void:
	var pos := global_position if is_local() else _smooth_pos
	var d := pos - _last_loco_pos
	_last_loco_pos = pos
	var horizontal := Vector2(d.x, d.z).length()
	_loco_speed = horizontal / maxf(delta, 0.0001)
	# At 144 Hz many frames contain no physics step. Classify the gait from the
	# last actual physics velocity, not a render delta that alternates zero and sprint.
	if is_local():
		var v := get_real_velocity()
		_loco_speed = Vector2(v.x, v.z).length()
	var grounded := is_on_floor() if is_local() else absf(d.y) / maxf(delta, 0.0001) < 1.0
	var walking := grounded and _loco_speed > min_step_speed and _loco_speed < sprint_speed * 3.0
	if walking:
		var stride := crouch_stride_length if crouching else (sprint_stride_length if _loco_speed > walk_speed * 1.25 else stride_length)
		_step_dist += horizontal
		_bob += horizontal / stride * PI
		if _step_dist >= stride:
			_step_dist = fmod(_step_dist, stride)
			footstep.emit(_floor_surface())
	else:
		_step_dist = 0.0
	if _avatar != null:
		_avatar_walk = lerpf(_avatar_walk, 1.0 if walking else 0.0, 1.0 - exp(-bob_blend_speed * delta))
		_avatar.animate(_bob, _avatar_walk, head_pitch)
		_avatar.set_thrusting(thrusting)
	if is_local():
		var target_h := crouch_head_height if crouching else stand_head_height
		_head_height = lerpf(_head_height, target_h, 1.0 - exp(-crouch_blend_speed * delta))
		_bob_amount = lerpf(_bob_amount, 1.0 if walking else 0.0, 1.0 - exp(-bob_blend_speed * delta))
		_land_dip = lerpf(_land_dip, 0.0, 1.0 - exp(-land_recover_speed * delta))
		var motion := 1.0 if bool(Settings.get_value("camera_motion", true)) else 0.0
		head.position = Vector3(
			cos(_bob) * bob_sway * _bob_amount * motion,
			_head_height + (sin(_bob) * sin(_bob) * bob_amplitude * _bob_amount - _land_dip) * motion, 0.0)
		if camera != null:
			_base_fov = float(Settings.get_value("fov", camera.fov))
			var target_fov := _base_fov + (sprint_fov_boost * motion if _sprint_view else 0.0)
			camera.fov = lerpf(camera.fov, target_fov, 1.0 - exp(-fov_blend_speed * delta))
		_update_viewmodel(motion)


## Feeds the first-person hands this frame's walk, sprint, button and aim state.
func _update_viewmodel(motion: float) -> void:
	if _viewmodel == null:
		return
	var blocked := is_input_blocked()
	var primary := not blocked and not _is_headless() and Input.is_action_pressed("primary")
	_viewmodel.vertical_speed = 0.0 if is_on_floor() else velocity.y
	_viewmodel.landing = clampf(_land_dip/maxf(land_dip_max,0.001),0.0,1.0)
	_viewmodel.set_motion(_bob, _bob_amount, _sprint_view, motion)
	_viewmodel.primary_held = primary
	_viewmodel.placing = _world != null and _world.building != null and _world.building.is_placing()
	_viewmodel.working = _scanning or (primary and _aim != null)
	_viewmodel.aim_point = aim_ray.get_collision_point() if aim_ray.is_colliding() else Vector3.INF
	_viewmodel.surface_distance = camera.global_position.distance_to(_viewmodel.aim_point) if _viewmodel.aim_point.is_finite() else INF


func _floor_surface() -> String:
	if is_local():
		for i in get_slide_collision_count():
			var c := get_slide_collision(i).get_collider() as Node
			if get_slide_collision(i).get_normal().y < 0.55:
				continue
			if c is StructurePiece:
				return "metal"
			if c and c.has_meta("surface"):
				return str(c.get_meta("surface"))
	return DEFAULT_SURFACE


# --- Held item ------------------------------------------------------------------------------------

func _on_inventory_changed(inventory_id: String) -> void:
	if inventory_id == InventoryService.player_inv_id(player_key):
		_refresh_held_item(true)
	elif inventory_id == InventoryService.equip_inv_id(player_key):
		refresh_gear()


## Local: how worn gear changes sprinting (cached; the inventory tells us when it changes).
func refresh_gear() -> void:
	if _world == null or _world.inventory == null:
		return
	_sprint_gear = maxf(min_gear_speed, 1.0 + _world.inventory.get_equipment_stat(player_key, sprint_speed_stat))
	_stamina_gear = maxf(0.0, 1.0 + _world.inventory.get_equipment_stat(player_key, stamina_drain_stat))


## Sprint speed (m/s) with the worn and held gear.
func get_sprint_speed() -> float:
	return maxf(walk_speed, sprint_speed * _sprint_gear) * _held_gear


## Local: set held_item_id from the selected hotbar slot.
func _refresh_held_item(stock_changed: bool = false) -> void:
	var inv: Inventory = _world.inventory.get_inventory(InventoryService.player_inv_id(player_key)) if _world and _world.inventory else null
	var id := ""
	if inv != null and selected_slot >= 0 and selected_slot < InventoryService.HOTBAR_SLOTS:
		id = str(inv.get_slot(selected_slot).get("id", ""))
	if stock_changed and _viewmodel != null:
		_viewmodel.warm_hotbar(inv)
	if held_item_id != id:
		_pending_consume = -1.0
		_pending_use = -1.0
		_use_cooldown = 0.0
		_apply_held_stats(Content.get_item(id) if id != "" else null)
	held_item_id = id


## Local: the side-grade stats of the item now in the hands (speed, scanner reach and cone).
func _apply_held_stats(held: ItemDef) -> void:
	_held_gear = maxf(min_gear_speed, 1.0 + held.get_stat(held_speed_stat)) if held != null else 1.0
	_holding_scanner = held != null and held.tool_kind == UnlockService.SCANNER_TOOL_KIND
	_scan_extra = held.get_stat(UnlockService.STAT_SCAN_REACH) if _holding_scanner else 0.0
	_wild_extra = held.get_stat(UnlockService.STAT_WILD_RANGE) if _holding_scanner else 0.0
	_scan_cone = held.get_stat(UnlockService.STAT_SCAN_CONE) if _holding_scanner else 0.0
	_cone_target = null
	_cone_wait = 0.0
	if aim_ray != null:
		aim_ray.target_position = Vector3.FORWARD * maxf(UnlockService.WILD_RANGE + _wild_extra, _normal_reach.length() + _scan_extra) \
				if _holding_scanner else _normal_reach


func _rebuild_held_mesh() -> void:
	_shown_held_id = DroneCharge.base_id(held_item_id)
	SeedGenes.ensure(held_item_id)  # a friend may hold a bred seed this peer has never seen
	var held_def: ItemDef = Content.get_item(_shown_held_id) if held_item_id != "" else null
	if _viewmodel != null:
		_held_mesh = _viewmodel.equip(held_def)
		return
	if _held_mesh:
		_held_mesh.queue_free()
		_held_mesh = null
	if _avatar != null:
		_avatar.set_holding(held_item_id != "", HeldItemModels.grip_tilt(held_def))
	if held_item_id == "":
		return
	_held_mesh = HeldItemModels.build(held_def)
	if _avatar != null and _avatar.get_hand() != null:
		_held_mesh.scale = Vector3.ONE * HeldItemModels.THIRD_PERSON_SCALE
		_avatar.get_hand().add_child(_held_mesh)
	else:
		hand.add_child(_held_mesh)


## The held item model currently shown (first-person on the local player, in the avatar's hand on
## others); null when nothing is held.
func get_held_model() -> Node3D:
	return _held_mesh

