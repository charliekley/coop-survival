class_name Player
extends CharacterBody3D
## First-person player avatar. The owning peer has authority over movement (client-side
## prediction); everything else (stats, inventory) is server-owned and lives in services.
## OWNER: agent A (player).

signal aim_target_changed(interactable: Interactable)
## Emitted on the local client when the hotbar selection changes.
signal selected_slot_changed(index: int)

const MOUSE_SENS_BASE := 0.0022

@export var walk_speed: float = 5.0
@export var sprint_speed: float = 8.5
@export var jump_velocity: float = 5.2
@export var accel: float = 12.0
@export var air_accel: float = 3.0
@export var interact_distance: float = 3.5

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

var _gravity: float = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
var _aim: Interactable = null
var _use_cooldown: float = 0.0

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var aim_ray: RayCast3D = $Head/AimRay
@onready var name_tag: Label3D = $NameTag
@onready var body_mesh: Node3D = $Body


func _ready() -> void:
	name_tag.text = display_name
	if is_local():
		camera.current = true
		body_mesh.visible = false
		name_tag.visible = false
		if not _is_headless():
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		camera.current = false
		set_physics_process(false)


func is_local() -> bool:
	return multiplayer.has_multiplayer_peer() and is_multiplayer_authority()


func get_world() -> World:
	return World.of(self)


func _is_headless() -> bool:
	return DisplayServer.get_name() == "headless"


func _unhandled_input(event: InputEvent) -> void:
	if not is_local() or input_locked:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var sens := MOUSE_SENS_BASE * float(Settings.get_value("mouse_sensitivity", 1.0))
		var m := event as InputEventMouseMotion
		rotate_y(-m.relative.x * sens)
		head_pitch = clampf(head_pitch - m.relative.y * sens, deg_to_rad(-89), deg_to_rad(89))
		head.rotation.x = head_pitch
	elif event.is_action_pressed("interact") and _aim:
		_aim.interact(self)
	for i in 8:
		if event.is_action_pressed("hotbar_%d" % (i + 1)):
			select_slot(i)
	if event.is_action_pressed("hotbar_next"):
		select_slot((selected_slot + 1) % 8)
	elif event.is_action_pressed("hotbar_prev"):
		select_slot((selected_slot + 7) % 8)


func select_slot(index: int) -> void:
	selected_slot = index
	selected_slot_changed.emit(index)


func _physics_process(delta: float) -> void:
	if not is_local():
		return
	var input_dir := Vector2.ZERO
	var wants_jump := false
	var sprinting := false
	if not input_locked:
		input_dir = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		wants_jump = Input.is_action_just_pressed("jump")
		sprinting = Input.is_action_pressed("sprint")
	move_with_input(input_dir, wants_jump, sprinting, delta)
	_update_aim()
	_update_use(delta)


## Movement step, separated from input so bots/tests can drive the player.
func move_with_input(input_dir: Vector2, wants_jump: bool, sprinting: bool, delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravity * delta
	elif wants_jump:
		velocity.y = jump_velocity
	var dir := (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	var speed := sprint_speed if sprinting else walk_speed
	var a := accel if is_on_floor() else air_accel
	velocity.x = lerpf(velocity.x, dir.x * speed, clampf(a * delta, 0.0, 1.0))
	velocity.z = lerpf(velocity.z, dir.z * speed, clampf(a * delta, 0.0, 1.0))
	move_and_slide()
	# Safety net: never fall through the world.
	if global_position.y < -200.0:
		var w := get_world()
		if w:
			global_position = w.environment.get_spawn_point()
			velocity = Vector3.ZERO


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
	if input_locked or not Input.is_action_pressed("primary") or _use_cooldown > 0.0:
		return
	use_primary()


## Use the held item on whatever we aim at. Returns true if something received the use.
func use_primary() -> bool:
	var item_def: ItemDef = Content.get_item(held_item_id)
	_use_cooldown = item_def.use_interval if item_def else 0.5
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


func _process(_delta: float) -> void:
	if not is_local():
		head.rotation.x = head_pitch
