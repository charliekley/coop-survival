class_name Viewmodel
extends Node3D
## The local player's first-person hands holding the selected item (child of the camera). Built only for
## the local player; other players see the third-person AstronautModel instead.
##
## Rendering: every hand and item material is a duplicate with BaseMaterial3D `fov_override` (its own
## FOV, independent of the gameplay FOV setting and the sprint FOV boost) and `z_clip_scale` (depth
## squashed toward the camera, so the hands draw over walls they would otherwise poke into). No extra
## viewport or camera: world lighting and shadows still fall on the hands; they cast no shadows. The own
## flashlight skips them (it starts beside them and burns them white); a soft fill light stands in for it.
##
## Animation is procedural: the right fist's frame (ViewmodelArm) is placed at the profile's rest pose
## plus equip raise, idle sway, look lag, walk bob, sprint lowering, the use motion (keyframes in the
## profile) and the held pose (drill / scanner / build tool) with its vibration. The item hangs in the
## right fist; a left fist holds two-handed items. Profiles come from data/config/viewmodel.tres.

var config: ViewmodelConfig
var profile: ViewmodelProfile
var item_def: ItemDef
## Inputs the player feeds each frame.
var primary_held: bool = false
var placing: bool = false
## True while the held tool is working on something (scanning a target, drilling a node).
var working: bool = false
## World-space point the crosshair is on (INF = nothing), for aim-following hold poses.
var aim_point: Vector3 = Vector3.INF

var _rig: Node3D
var _torch_fill: OmniLight3D
var _grips: ViewmodelGrips
var _left_fit := PackedFloat32Array()
var _right: ViewmodelArm
var _left: ViewmodelArm
var _mount: Node3D
var _model: Node3D
var _scan_level: MeshInstance3D
## Hidden models stay attached to the grip. Only live hotbar items are warmed.
var _prepared: Dictionary[String, Node3D] = {}
var _wanted: Array[String] = []
var _pending: Array[String] = []
var _requests: Dictionary[String,String] = {}
# The dummy renderer can race material creation in background scene loads.
# Preserve the same queued grip and collection order on a single thread there.
var _threaded_models := DisplayServer.get_name() != "headless"
var _accent: Color = SuitPalette.color(SuitPalette.DEFAULT_ID)
var _gesture := ""
var _gesture_t := 0.0
var _gesture_length := 0.5
var _lag := Vector2.ZERO
var _time: float = 0.0
var _equip_t: float = 1.0
var _use_t: float = -1.0
var _fade_from: Transform3D = Transform3D.IDENTITY
var _fade_t: float = 1.0
var _hold: float = 0.0
var _lift := 0.0
var vertical_speed := 0.0
var landing := 0.0
var _sprint: float = 0.0
var _bob_phase: float = 0.0
var _walk: float = 0.0
var _sprinting: bool = false
var _clearance := 0.0
var surface_distance := INF
var _motion_scale: float = 1.0
var _look: Vector2 = Vector2.ZERO


func _init(p_config: ViewmodelConfig = null) -> void:
	name = "Viewmodel"
	config = p_config if p_config != null else ViewmodelConfig.load_default()
	_grips = ViewmodelGrips.load_default()
	_rig = Node3D.new()
	_rig.name = "Rig"
	add_child(_rig)
	var arms := ViewmodelArm.load_pair(config.arms_model)
	if arms.size() == 2:
		_right = arms[0]
		_left = arms[1]
		_right.prepare(config.fov, config.z_clip_scale)
		_left.prepare(config.fov, config.z_clip_scale)
		_rig.add_child(_right)
	_mount = Node3D.new()
	_mount.name = "ItemMount"
	if _right != null:
		_right.get_grip().add_child(_mount)
	else:
		_rig.add_child(_mount)
	if _left != null:
		add_child(_left)
	_torch_fill = OmniLight3D.new()
	_torch_fill.name = "TorchFill"
	_torch_fill.light_cull_mask = ViewmodelArm.RENDER_LAYER
	_torch_fill.light_energy = config.torch_fill_energy
	_torch_fill.omni_range = config.torch_fill_range
	_torch_fill.position = config.torch_fill_position
	_torch_fill.visible = false
	add_child(_torch_fill)
	set_suit_color(_accent)
	visible = false


func _process(delta: float) -> void:
	advance(delta)
	_warm_next()


## Lights the hands for `torch`, the player's own flashlight, which itself passes them by.
func set_torch(torch: SpotLight3D, on: bool) -> void:
	torch.light_cull_mask &= ~ViewmodelArm.RENDER_LAYER
	_torch_fill.light_color = torch.light_color
	_torch_fill.visible = on


# --- setup -----------------------------------------------------------------------------------------

## Called on inventory changes only. Loading is asynchronous, instantiation and material
## preparation stay on the scene thread, at most one speculative model per frame.
func warm_hotbar(inv: Inventory) -> void:
	_wanted.clear()
	_pending.clear()
	if inv != null:
		for i in mini(inv.size(), InventoryService.HOTBAR_SLOTS):
			var id := DroneCharge.base_id(str(inv.get_slot(i).get("id", "")))
			if id.is_empty() or _wanted.has(id):
				continue
			_wanted.append(id)
			if not _prepared.has(id) and not _requests.has(id):
				_pending.append(id)
	_prune()


func _prune() -> void:
	for id: String in _prepared.keys():
		if not _wanted.has(id) and _prepared[id] != _model:
			_prepared[id].queue_free()
			_prepared.erase(id)


## Keep a stable grip node even when the selected model is still streaming.
## This lets interaction and the equip animation start on the selection frame.
func _request(id: String) -> Node3D:
	var def := Content.get_item(id)
	var path := HeldItemModels.model_path(def)
	var model: Node3D
	if not path.is_empty() and (not _threaded_models or _requests.has(id) or ResourceLoader.load_threaded_request(path,"PackedScene") == OK):
		_requests[id] = path
		model = Node3D.new()
		model.name = "HeldModel"
	else:
		model = HeldItemModels.build_primitive(def)
		_finish_model(id,model)
	model.visible = false
	_mount.add_child(model)
	_prepared[id] = model
	return model


func _finish_model(id: String, model: Node3D) -> void:
	if id == "scanner" and model.has_node("Model"):
		_scan_level = InstrumentPanel.new().scanner(model)
	ViewmodelArm.prepare_materials(model,config.fov,config.z_clip_scale)


func _collect(id: String) -> bool:
	var path := _requests[id]
	if _threaded_models and ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return false
	var scene: PackedScene
	if _threaded_models:
		scene = ResourceLoader.load_threaded_get(path) as PackedScene
	elif _prepared.has(id):
		scene = load(path) as PackedScene
	_requests.erase(id)
	if not _prepared.has(id):
		return true
	var model := _prepared[id]
	var part := HeldItemModels.instantiate_model(scene) if scene != null else null
	if part == null:
		part = HeldItemModels.build_primitive(Content.get_item(id))
	model.add_child(part)
	_finish_model(id,model)
	return true


func _warm_next() -> void:
	# Finish the active slot first. Limit scene creation to one per frame.
	var active := item_def.id if item_def != null else ""
	if _requests.has(active) and _collect(active):
		return
	if not _requests.is_empty():
		for id: String in _requests.keys():
			if id != active and _collect(id):
				return
		return
	while not _pending.is_empty():
		var id: String = _pending.pop_front()
		if not _prepared.has(id):
			_request(id)
			return


func _exit_tree() -> void:
	if _threaded_models:
		for path: String in _requests.values():
			ResourceLoader.load_threaded_get(path)
	_requests.clear()


func set_scan_level(fraction: float) -> void:
	if not is_instance_valid(_scan_level):
		return
	_scan_level.visible = fraction > 0.0
	if _scan_level.visible:
		_scan_level.scale.x = minf(fraction, 1.0)
		_scan_level.position.x = (_scan_level.scale.x - 1.0) * InstrumentPanel.SCALE_WIDTH * 0.5


func equip(def: ItemDef) -> Node3D:
	var model: Node3D = null
	if def != null:
		model = _prepared.get(def.id)
		if model == null:
			model = _request(def.id)
	set_item(def, model)
	_prune()
	return _model


## Shows `model` (an item model pointing along -Z, grip at the origin) in the hands with the item's
## profile and plays the equip raise. A null def hides the hands.
func set_item(def: ItemDef, model: Node3D) -> void:
	if _model != null and is_instance_valid(_model):
		_model.visible = false
		if item_def == null or _prepared.get(item_def.id) != _model:
			_model.queue_free()
	_model = null
	_gesture = ""
	_rig.visible = true
	_lag = Vector2.ZERO
	_look = Vector2.ZERO
	item_def = def
	_use_t = -1.0
	_fade_t = 1.0
	_hold = 0.0
	if def == null or model == null:
		profile = null
		if model != null:
			model.queue_free()
		visible = false
		return
	profile = config.resolve(def)
	_model = model
	if model.get_parent() != _mount:
		ViewmodelArm.prepare_materials(model, config.fov, config.z_clip_scale)
		_mount.add_child(model)
	model.visible = true
	var fit: Dictionary = _grips.fits.get(_grip_id(def), {})
	if profile.hold_style == "":
		_mount.transform = profile.grip.affine_inverse()
	elif fit.has("mount"):
		_mount.transform = fit.mount
	else:
		_mount.transform = ViewmodelGrips.from_bounds(profile.hold_style, ViewmodelGrips.bounds_of(model))
	var loose := PackedFloat32Array()
	if profile.hold_style != "" and fit.is_empty():
		loose.resize(5)
		loose.fill(ViewmodelGrips.OPEN_HAND)
	if _right != null:
		_right.set_fit(fit.get("right", loose))
		_right.set_curl(profile.finger_curl)
	if _left != null:
		_left_fit = fit.get("left", PackedFloat32Array())
		_left.visible = profile.two_handed
		_left.set_fit(_left_fit)
		_left.set_curl(profile.left_finger_curl)
	_equip_t = 0.0
	visible = true
	_apply()


## Bred seeds and charged drones share the fit of the plain item.
static func _grip_id(def: ItemDef) -> String:
	return DroneCharge.base_id(def.id).get_slice("~", 0)


func set_suit_color(color: Color) -> void:
	_accent = color
	for arm: ViewmodelArm in [_right, _left]:
		if arm != null:
			arm.set_accent(color)


## Walk/sprint state from the player: bob phase (radians), walk amount 0..1, sprinting, and the
## camera motion setting (0 turns bob and sway off).
func set_motion(bob_phase: float, walk: float, sprinting: bool, motion_scale: float = 1.0) -> void:
	_bob_phase = bob_phase
	_walk = walk
	_sprinting = sprinting
	_motion_scale = motion_scale


## Mouse look in pixels: the hands lag behind the turn a little.
func add_look(relative: Vector2) -> void:
	var lim := config.look_sway_max
	_look = (_look + relative * config.look_sway_per_pixel).clamp(Vector2(-lim, -lim), Vector2(lim, lim))


# --- use -------------------------------------------------------------------------------------------

## Starts the item's use motion for a primary use. Returns the seconds until its effect should land
## (0 = now).
func play_use() -> float:
	if profile == null or not profile.use_on_primary:
		return 0.0
	return _start_use()


## Starts the bring-to-visor motion for the Consume key. Returns the seconds until the item is eaten
## (0 = now; also when the held item doesn't animate on consume).
func play_consume() -> float:
	if profile == null or not profile.use_on_consume:
		return 0.0
	return _start_use()


func _start_use() -> float:
	if not profile.has_use_motion():
		return 0.0
	if _gesture != "":
		_finish_gesture()
	if is_using():
		_fade_from = profile.sample_use(_use_t)
		_fade_t = 0.0
	_use_t = 0.0
	return profile.hit_delay()


func is_using() -> bool:
	return _use_t >= 0.0 and _use_t < 1.0


## 0..1 progress of the running use motion (-1 = none).
func get_use_progress() -> float:
	return _use_t if is_using() else -1.0


func is_equipping() -> bool:
	return _equip_t < 1.0


## 0..1 blend of the held pose (drill pushed forward, scanner raised).
func get_hold() -> float:
	return _hold


func get_right_arm() -> ViewmodelArm:
	return _right


func get_left_arm() -> ViewmodelArm:
	return _left


func get_held_model() -> Node3D:
	return _model


func get_rig() -> Node3D:
	return _rig


## The rest transform of the right fist in camera space for the current profile.
func get_rest_transform() -> Transform3D:
	if profile == null:
		return Transform3D.IDENTITY
	return Transform3D(Basis.from_euler(profile.rest_rotation), profile.rest_position)


# --- animation -------------------------------------------------------------------------------------

## One animation step (called from _process; tests call it directly).
func advance(delta: float) -> void:
	_time += delta
	if _gesture != "":
		_gesture_t += delta / _gesture_length
		if _gesture_t >= 1.0:
			_finish_gesture()
	if profile == null:
		if _gesture != "":
			_pose_gesture()
		return
	var camera := get_parent() as Camera3D
	if camera != null and camera.is_inside_tree():
		var down := smoothstep(config.pitch_start, config.pitch_full, camera.global_basis.z.y)
		var close := 1.0 - smoothstep(0.14, config.near_distance, surface_distance)
		var goal := maxf(down, close)
		_clearance = lerpf(_clearance, goal, 1.0 - exp(-config.lower_speed * delta))
	if _equip_t < 1.0:
		_equip_t = minf(1.0, _equip_t + delta / maxf(config.equip_time, 0.001))
	if _use_t >= 0.0:
		_use_t += delta / maxf(profile.use_time, 0.001)
		if _use_t >= 1.0:
			_use_t = -1.0
	if _fade_t < 1.0:
		_fade_t = minf(1.0, _fade_t + delta / maxf(config.use_crossfade, 0.001))
	var want_hold := (profile.hold_on_primary and primary_held) or (profile.hold_when_placing and placing)
	_hold = move_toward(_hold, 1.0 if want_hold and not _sprinting else 0.0, profile.hold_blend_speed * delta)
	var target_lift := -clampf(vertical_speed/7.0,-0.7,1.0)*config.jump_lag + landing*config.landing_rebound
	_lift = lerpf(_lift,target_lift,1.0-exp(-config.air_blend_speed*delta))
	_sprint = lerpf(_sprint, 1.0 if _sprinting else 0.0, 1.0 - exp(-config.sprint_blend_speed * delta))
	# A drill follows turns more slowly than a pocket tool.
	var response := 13.0 if profile.two_handed else 23.0
	_lag = _lag.lerp(_look, 1.0 - exp(-response * delta))
	_look = _look.lerp(Vector2.ZERO, 1.0 - exp(-config.look_sway_return * delta))
	_apply()


## The whole pose offset on top of rest: (position in camera space, euler rotation about the fist).
func _offset() -> Array:
	var pos := Vector3.ZERO
	var rot := Vector3.ZERO
	# Equip: rise from below, easing out.
	var e := 1.0 - ease(_equip_t, 0.4)
	pos += config.equip_position * e
	rot += config.equip_rotation * e
	# Idle breathing and look lag.
	var m := _motion_scale
	pos.y += sin(_time * TAU * config.idle_rate) * config.idle_amplitude * m
	pos.x += sin(_time * TAU * config.idle_rate * 0.5) * config.idle_amplitude * 0.5 * m
	rot.y += _lag.x * m
	rot.x += _lag.y * m
	rot.z -= _lag.x * 0.31 * m
	if _gesture != "":
		var free := _reach_amount()
		pos += Vector3(0.048, -0.066, 0.0) * free
		rot.z -= 0.09 * free
	# Walk bob: a figure eight, one side-to-side per two strides.
	var w := _walk * m * (1.0 - _hold * 0.5)
	pos.x += cos(_bob_phase) * config.bob_side * w
	pos.y -= sin(_bob_phase) * sin(_bob_phase) * config.bob_up * w
	rot.z += cos(_bob_phase) * config.bob_roll * w
	# Free up the centre when examining the ground or walking into a surface.
	# Ease the adjustment out as an active swing takes over.
	var weight := _clearance * (1.0 - 0.8 * _hold) * (1.0 - _sprint)
	if is_using():
		weight *= 1.0 - sin(PI * _use_t)
	pos += config.lower_offset * weight
	rot.x -= 0.11 * weight
	# Gentle hand inertia on takeoff and touchdown, independent of the camera dip.
	var air := _lift * m * (1.0-_hold) * (0.0 if is_using() else 1.0)
	pos.y += air
	rot.x += air * 1.6
	# Sprint lowering.
	pos += config.sprint_position * _sprint
	rot += config.sprint_rotation * _sprint
	# Held pose with vibration, turned toward the aim point.
	if _hold > 0.0:
		var h := ease(_hold, -1.8)
		pos += profile.hold_position * h
		rot += profile.hold_rotation * h
		rot += _aim_turn() * h
		var strength := h * (1.0 if working else profile.idle_shake_share)
		var f := _time * TAU * profile.shake_frequency
		pos += Vector3(sin(f * 1.31), sin(f * 0.97 + 1.7), sin(f * 1.13 + 0.6)) * profile.shake_position * strength
		rot += Vector3(sin(f * 1.07 + 2.1), sin(f * 0.89), sin(f * 1.21 + 0.4)) * profile.shake_rotation * strength
	return [pos, rot]


## Small yaw/pitch toward the crosshair target (scanner pointing at what it scans).
func _aim_turn() -> Vector3:
	if profile.aim_follow <= 0.0 or not aim_point.is_finite() or not is_inside_tree():
		return Vector3.ZERO
	var local := global_transform.affine_inverse() * aim_point
	var from := profile.rest_position + profile.hold_position
	var d := local - from
	if d.length_squared() < 0.0001:
		return Vector3.ZERO
	var yaw := atan2(-d.x, -d.z)
	var pitch := atan2(d.y, Vector2(d.x, d.z).length())
	var lim := profile.aim_follow_max
	return Vector3(clampf(pitch * profile.aim_follow, -lim, lim), clampf(yaw * profile.aim_follow, -lim, lim), 0.0)


func _apply() -> void:
	if profile == null:
		return
	var off := _offset()
	var base := Transform3D(Basis.from_euler(profile.rest_rotation + (off[1] as Vector3)),
		profile.rest_position + (off[0] as Vector3))
	var motion := profile.sample_use(_use_t) if is_using() else Transform3D.IDENTITY
	if _fade_t < 1.0:
		motion = _fade_from.interpolate_with(motion, ease(_fade_t, -1.5))
	# Use motion: position in camera space, rotation about the fist.
	_rig.transform = Transform3D(motion.basis * base.basis, base.origin + motion.origin)
	_pose_arms()
	if _right != null:
		var tension := (0.025 * _hold + 0.018 * _sprint) - 0.16 * (1.0 - smoothstep(0.05,0.82,_equip_t))
		_right.set_curl(profile.finger_curl + snappedf(tension,0.005))
	if _gesture != "":
		_pose_gesture()


## Points the forearms along the profile's reach directions: the right one by bending the wrist, the
## left one by turning its fist about the handle first (it stays on the handle at left_grip).
func _pose_arms() -> void:
	if _right != null:
		_right.aim_forearm(_rig.transform.basis.inverse() * profile.reach, config.max_wrist_bend)
	if _left == null or not profile.two_handed:
		return
	var item := _rig.transform * _mount.transform
	var on_handle := item * profile.left_grip
	var handle := on_handle.basis.y.normalized()
	var reach := profile.left_reach.normalized()
	var back := reach - handle * reach.dot(handle)
	if back.length_squared() < 0.0001:
		back = on_handle.basis.z
	back = back.normalized()
	_left.transform = Transform3D(Basis(handle.cross(back), handle, back), on_handle.origin)
	_left.aim_forearm(_left.transform.basis.inverse() * profile.left_reach, config.max_wrist_bend)

## Cosmetic only. Leave requests, menus and tool hit timing on the original input frame.
func gesture(kind: String) -> void:
	if _left == null or _gesture != "" or is_using() or kind not in ["gather","crate","tap"]:
		return
	_gesture = kind
	_gesture_t = 0.0
	_gesture_length = 0.43 if kind == "tap" else (0.57 if kind == "crate" else 0.48)
	visible = true
	_rig.visible = profile != null
	_left.visible = true
	_left.set_fit(PackedFloat32Array())
	_apply()
	if profile == null:
		_pose_gesture()


func _reach_amount() -> float:
	return smoothstep(0.0,0.43,_gesture_t) * (1.0 - smoothstep(0.58,1.0,_gesture_t))


func _pose_gesture() -> void:
	var t := _gesture_t
	var reach := _reach_amount()
	var contact := smoothstep(0.32,0.55,t)
	var support := profile != null and profile.two_handed
	var start := _left.transform if support else Transform3D(Basis.IDENTITY, Vector3(-0.25,-0.4,-0.30))
	var target := Vector3(-0.077,-0.105,-0.47)
	var turn := Vector3(-0.12,-0.28,0.36)
	var curl := -0.72 + 0.64 * contact
	var point := 0.0
	match _gesture:
		"tap":
			target = Vector3(-0.055,-0.034,-0.47)
			target.z += 0.038 * smoothstep(0.45,0.61,t)
			turn = Vector3(0.16,0.23,0.09)
			curl = -0.105
			point = 0.74
		"crate":
			target.y += 0.07 * smoothstep(0.47,0.7,t)
			target.z += 0.078 * contact
			turn.z += 0.42 * contact
		"gather":
			var pinch := smoothstep(0.45,0.69,t)
			curl = -0.86 + 0.79 * pinch
			target.x = -0.047 - 0.058 * pinch
			target.y = -0.053 - 0.073 * pinch
			target.z += 0.11 * pinch
	_left.transform = start.interpolate_with(Transform3D(Basis.from_euler(turn),target),reach)
	_left.position.x -= 0.04 * sin(PI * reach)
	_left.set_curl(lerpf(profile.left_finger_curl if support else -0.28,curl,reach),point * reach)
	var elbow := Vector3(-0.36,-0.48,1.0)
	if support:
		elbow = profile.left_reach.lerp(elbow,reach)
	_left.aim_forearm(_left.basis.inverse() * elbow,config.max_wrist_bend)

func _finish_gesture() -> void:
	_gesture = ""
	_left.set_fit(_left_fit if profile != null else PackedFloat32Array())
	_left.visible = profile != null and profile.two_handed
	_left.set_curl(profile.left_finger_curl if profile else 0.0)
	visible = profile != null
