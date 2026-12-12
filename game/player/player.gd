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

@export var walk_speed: float = 5.0
@export var sprint_speed: float = 8.5
@export var jump_velocity: float = 5.2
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
@export_group("Held item")
@export var held_view_offset: Vector3 = Vector3(0.32, -0.28, -0.55)
## First-person held model tilt (radians) and the swing played on each use.
@export var held_view_rotation: Vector3 = Vector3(0.1, 0.15, 0.0)
@export var held_swing_angle: float = 0.6
@export var held_swing_time: float = 0.16

var peer_id: int = 1
var player_key: String = ""
var display_name: String = "Player"
## Replicated: head pitch and currently held item (for other players' view).
var head_pitch: float = 0.0
var held_item_id: String = ""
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
var _swing_tween: Tween
var _held_rest_rotation: Vector3 = Vector3.ZERO

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var aim_ray: RayCast3D = $Head/AimRay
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
		selected_slot_changed.connect(func(_i: int) -> void: _refresh_held_item())
		_refresh_held_item()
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
	if key == player_key and _avatar != null:
		_avatar.set_suit_color(color_id)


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
	rotate_y(-relative.x * sens)
	var pitch_sign := -1.0 if bool(Settings.get_value("invert_y", false)) else 1.0
	head_pitch = clampf(head_pitch - relative.y * sens * pitch_sign, deg_to_rad(-89), deg_to_rad(89))
	head.rotation.x = head_pitch


func _unhandled_input(event: InputEvent) -> void:
	if not is_local() or is_input_blocked():
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		apply_look((event as InputEventMouseMotion).relative)
	elif event.is_action_pressed("interact") and _aim:
		_aim.interact(self)
	elif event.is_action_pressed("consume") and _world and _world.inventory:
		_world.inventory.request_consume(selected_slot)
	elif event.is_action_pressed("flashlight"):
		flashlight_on = not flashlight_on
	elif event.is_action_pressed("ping") and _world and _world.players:
		var at := ping_target()
		if at.is_finite():
			_world.players.request_ping(at)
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
	var blocked := is_input_blocked()
	if not blocked:
		input_dir = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		wants_jump = Input.is_action_just_pressed("jump")
		wants_thrust = Input.is_action_pressed("jump")
		sprinting = Input.is_action_pressed("sprint")
		wants_crouch = Input.is_action_pressed("crouch")
	move_with_input(input_dir, wants_jump, sprinting, delta, wants_crouch, wants_thrust)
	_update_aim()
	_update_use(delta)


## Movement step, separated from input so bots/tests can drive the player.
func move_with_input(input_dir: Vector2, wants_jump: bool, sprinting: bool, delta: float, wants_crouch: bool = false,
		wants_thrust: bool = false) -> void:
	_update_crouch(wants_crouch)
	var moving := input_dir.length_squared() > 0.01
	var sprint_now := sprinting and moving and not crouching and not _exhausted and stamina > 0.0
	var thrust := get_thrust() if wants_thrust and not is_on_floor() and not _exhausted and stamina > 0.0 else 0.0
	thrusting = thrust > 0.0
	_update_stamina(sprint_now or thrusting, delta)
	if not is_on_floor():
		velocity.y -= _gravity * delta
		if thrusting and velocity.y < thrust_max_rise_speed:
			velocity.y = minf(velocity.y + thrust * delta, thrust_max_rise_speed)
	elif wants_jump and not crouching:
		velocity.y = jump_velocity
	var dir := (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	var speed := crouch_speed if crouching else (sprint_speed if sprint_now else walk_speed)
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


## Upward acceleration from equipped gear (0 without a thruster pack).
func get_land_dip() -> float:
	return _land_dip


func get_thrust() -> float:
	if _world == null or _world.inventory == null:
		return 0.0
	return _world.inventory.get_equipment_stat(player_key, thrust_stat)


func _update_stamina(sprint_now: bool, delta: float) -> void:
	if sprint_now:
		stamina = maxf(0.0, stamina - stamina_drain_per_s * delta)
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
		if target and aim_ray.get_collision_point().distance_to(aim_ray.global_position) > target.max_distance:
			target = null
	if target != _aim:
		_aim = target
		aim_target_changed.emit(_aim)


func _update_use(delta: float) -> void:
	_use_cooldown = maxf(0.0, _use_cooldown - delta)
	if is_input_blocked() or not Input.is_action_pressed("primary") or _use_cooldown > 0.0:
		return
	# The build placer owns the primary button while placing.
	if _world and _world.building and _world.building.is_placing():
		return
	use_primary()


## Use the held item on whatever we aim at. Returns true if something received the use.
func use_primary() -> bool:
	var item_def: ItemDef = Content.get_item(held_item_id)
	_use_cooldown = item_def.use_interval if item_def else 0.5
	if item_def != null and item_def.tool_kind != "" and item_def.tool_kind != "scanner":
		_swing_held()
	if _aim:
		_aim.use(self, held_item_id)
		return true
	return false


func get_aim_target() -> Interactable:
	return _aim


## World-space aim ray (origin, direction) from the camera.
func get_aim_origin() -> Vector3:
	return camera.global_position


func get_aim_direction() -> Vector3:
	return -camera.global_basis.z


## Server -> owning peer: move the player (respawn, teleport). "any_peer" because the node's
## authority is the owning client, so we check by hand that the server sent it.
@rpc("any_peer", "call_local", "reliable")
func teleport(pos: Vector3) -> void:
	if multiplayer.get_remote_sender_id() > 1:
		return
	global_position = pos
	velocity = Vector3.ZERO


func _process(delta: float) -> void:
	if not is_local():
		head.rotation.x = head_pitch
		_smooth_remote(delta)
	_update_locomotion(delta)
	_update_thrust_sound()
	if held_item_id != _shown_held_id:
		_rebuild_held_mesh()


func _smooth_remote(delta: float) -> void:
	var t := 1.0 - exp(-remote_smooth_rate * delta)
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
	var grounded := is_on_floor() if is_local() else absf(d.y) / maxf(delta, 0.0001) < 1.0
	var walking := grounded and _loco_speed > min_step_speed and _loco_speed < sprint_speed * 3.0
	if walking:
		var stride := crouch_stride_length if crouching else (sprint_stride_length if _loco_speed > walk_speed * 1.25 else stride_length)
		_step_dist += horizontal
		_bob += horizontal / stride * PI
		if _step_dist >= stride:
			_step_dist = 0.0
			footstep.emit(_floor_surface())
	else:
		_step_dist = 0.0
	if _avatar != null:
		_avatar_walk = lerpf(_avatar_walk, 1.0 if walking else 0.0, clampf(bob_blend_speed * delta, 0.0, 1.0))
		_avatar.animate(_bob, _avatar_walk, head_pitch)
		_avatar.set_thrusting(thrusting)
	if is_local():
		var target_h := crouch_head_height if crouching else stand_head_height
		_head_height = lerpf(_head_height, target_h, clampf(crouch_blend_speed * delta, 0.0, 1.0))
		_bob_amount = lerpf(_bob_amount, 1.0 if walking else 0.0, clampf(bob_blend_speed * delta, 0.0, 1.0))
		_land_dip = lerpf(_land_dip, 0.0, clampf(land_recover_speed * delta, 0.0, 1.0))
		var motion := 1.0 if bool(Settings.get_value("camera_motion", true)) else 0.0
		head.position = Vector3(
			cos(_bob) * bob_sway * _bob_amount * motion,
			_head_height + (absf(sin(_bob)) * bob_amplitude * _bob_amount - _land_dip) * motion, 0.0)
		if camera != null:
			_base_fov = float(Settings.get_value("fov", camera.fov))
			var target_fov := _base_fov + (sprint_fov_boost * motion if _sprint_view else 0.0)
			camera.fov = lerpf(camera.fov, target_fov, clampf(fov_blend_speed * delta, 0.0, 1.0))


func _floor_surface() -> String:
	if is_local():
		for i in get_slide_collision_count():
			var c := get_slide_collision(i).get_collider() as Node
			if c and c.has_meta("surface"):
				return str(c.get_meta("surface"))
	return DEFAULT_SURFACE


# --- Held item ------------------------------------------------------------------------------------

func _on_inventory_changed(inventory_id: String) -> void:
	if inventory_id == InventoryService.player_inv_id(player_key):
		_refresh_held_item()


## Local: set held_item_id from the selected hotbar slot.
func _refresh_held_item() -> void:
	var inv: Inventory = _world.inventory.get_inventory(InventoryService.player_inv_id(player_key)) if _world and _world.inventory else null
	var id := ""
	if inv != null and selected_slot >= 0 and selected_slot < InventoryService.HOTBAR_SLOTS:
		id = str(inv.get_slot(selected_slot).get("id", ""))
	held_item_id = id


func _rebuild_held_mesh() -> void:
	_shown_held_id = held_item_id
	if _held_mesh:
		_held_mesh.queue_free()
		_held_mesh = null
	var held_def: ItemDef = Content.get_item(held_item_id) if held_item_id != "" else null
	if _avatar != null:
		_avatar.set_holding(held_item_id != "", HeldItemModels.grip_tilt(held_def))
	if held_item_id == "":
		return
	_held_mesh = HeldItemModels.build(held_def)
	if is_local():
		_held_rest_rotation = held_view_rotation + HeldItemModels.view_tilt(held_def)
		_held_mesh.position = held_view_offset
		_held_mesh.rotation = _held_rest_rotation
		_held_mesh.scale = Vector3.ONE * HeldItemModels.view_scale(held_def)
		camera.add_child(_held_mesh)
	elif _avatar != null and _avatar.get_hand() != null:
		_held_mesh.scale = Vector3.ONE * HeldItemModels.THIRD_PERSON_SCALE
		_avatar.get_hand().add_child(_held_mesh)
	else:
		hand.add_child(_held_mesh)


## The held item model currently shown (first-person on the local player, in the avatar's hand on
## others); null when nothing is held.
func get_held_model() -> Node3D:
	return _held_mesh


## Quick downward swing of the first-person held model (local feedback for gathering/fighting).
func _swing_held() -> void:
	if _held_mesh == null or not is_local():
		return
	if _swing_tween != null:
		_swing_tween.kill()
	_held_mesh.rotation = _held_rest_rotation
	_swing_tween = create_tween()
	_swing_tween.tween_property(_held_mesh, "rotation:x", _held_rest_rotation.x - held_swing_angle, held_swing_time * 0.4)
	_swing_tween.tween_property(_held_mesh, "rotation:x", _held_rest_rotation.x, held_swing_time * 0.6)