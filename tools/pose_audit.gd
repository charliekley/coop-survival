extends Node
## Checks the first-person hands without a renderer: the held items' boxes and the skinned arm mesh
## against the camera's near plane in every motion, the open elbow end staying off screen, and how far
## the gloves sink into the item they hold. Look at tools/hands_sheet.tscn for everything else.
##   godot --headless --path . res://tools/pose_audit.tscn -- [--only=medkit,rope] [--verbose]
const STEPS := 18
const ARM_STEPS := 6
const MOTIONS: Array[String] = ["equip", "sprint", "look_down", "use", "hold", "jump", "tap", "gather", "crate"]
## The widest and narrowest screens checked for a visible elbow (width / height).
const ASPECTS: Array[float] = [1.25, 1.7778, 2.3704]
## A glove is padded: this much overlap with the item reads as a firm grip.
const SINK_OK := 0.007

var checked := 0
var failures := 0
var _camera: Camera3D
var _vm: Viewmodel


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var only: PackedStringArray = []
	var verbose := false
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=").split(",")
		verbose = verbose or a == "--verbose"
	_camera = Camera3D.new()
	add_child(_camera)
	_camera.near = .05
	_vm = Viewmodel.new()
	_camera.add_child(_vm)
	_vm.set_process(false)
	var elbows := 0
	var arms := 0
	var sunk := 0
	var loose := 0
	for def: ItemDef in Content.items.values():
		if not only.is_empty() and def.id not in only:
			continue
		var model := HeldItemModels.build(def)
		_vm.set_item(def, model)
		_check_item(def, model)
		var arm := _check_arm(def)
		arms += int(arm[0])
		elbows += int(arm[1])
		var grip := _grip_report(model)
		if grip.x > SINK_OK:
			sunk += 1
		if grip.y > SINK_OK:
			loose += 1
		if verbose or grip.x > SINK_OK or grip.y > SINK_OK:
			print("Grip %s sinks %.1f mm, gap %.1f mm" % [def.id, grip.x * 1000.0, grip.y * 1000.0])
		_vm.set_item(null, null)
	print("Checked %d poses for %d items, %d near-plane candidates" % [checked, Content.items.size(), failures])
	print("Arm mesh: %d items reach the near plane, %d show an open elbow" % [arms, elbows])
	print("Grip: %d items sink into the glove, %d float off it" % [sunk, loose])
	_camera.queue_free()
	await get_tree().process_frame
	get_tree().quit(1 if failures + arms + elbows > 0 else 0)


func _set_pose(pose: String, t: float) -> void:
	_vm._equip_t = t if pose == "equip" else 1.0
	_vm._sprint = t if pose == "sprint" else 0.0
	_vm._clearance = t if pose == "look_down" else 0.0
	_vm._use_t = t if pose == "use" and _vm.profile.has_use_motion() else -1.0
	_vm._hold = t if pose == "hold" and (_vm.profile.hold_on_primary or _vm.profile.hold_when_placing) else 0.0
	_vm._lift = lerpf(-_vm.config.jump_lag, _vm.config.landing_rebound, t) if pose == "jump" else 0.0
	_vm._walk = _vm._sprint
	_vm._bob_phase = TAU * t
	if pose in ["tap", "gather", "crate"]:
		if _vm._gesture != pose:
			_vm._finish_gesture()
			_vm.gesture(pose)
		_vm._gesture_t = t
	elif _vm._gesture != "":
		_vm._finish_gesture()
	_vm._apply()


func _check_item(def: ItemDef, model: Node3D) -> void:
	var bounds: Array[AABB] = []
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		bounds.append(model.global_transform.affine_inverse() * mesh.global_transform * mesh.get_aabb())
	var worst := -INF
	var phase := ""
	for pose: String in MOTIONS:
		for frame in STEPS + 1:
			_set_pose(pose, float(frame) / STEPS)
			checked += 1
			var xf := _camera.global_transform.affine_inverse() * model.global_transform
			for box: AABB in bounds:
				var z := (xf * box).end.z
				if z > worst:
					worst = z
					phase = pose
	if worst > -_camera.near:
		print("Check ", def.id, " ", phase, " ", worst)
		failures += 1


## [touches the near plane inside the picture, shows its open elbow end] over every motion.
func _check_arm(def: ItemDef) -> Array[bool]:
	var out: Array[bool] = [false, false]
	var half := tan(deg_to_rad(_vm.config.fov) * 0.5)
	for pose: String in MOTIONS:
		for frame in ARM_STEPS + 1:
			var t := float(frame) / ARM_STEPS
			_set_pose(pose, t)
			for arm: ViewmodelArm in [_vm.get_right_arm(), _vm.get_left_arm()]:
				if arm == null or not arm.is_visible_in_tree():
					continue
				var xf := _camera.global_transform.affine_inverse() * arm.global_transform
				for v: Vector3 in HandProbe.skinned(arm)[0]:
					var p := xf * v
					var deep := -p.z
					var seen := absf(p.y) < half * deep and absf(p.x) < half * deep * ASPECTS[-1]
					if not seen:
						continue
					if deep < _camera.near and not out[0]:
						out[0] = true
						print("Arm %s %s %.2f reaches the near plane" % [def.id, pose, t])
					if arm.is_open_end(v) and not out[1]:
						out[1] = true
						print("Arm %s %s %.2f shows the elbow at %.2f, %.2f" % [def.id, pose, t,
							p.x / (half * deep), p.y / (half * deep)])
	return out


## Deepest glove vertex inside the item and the nearest gap between them, both in metres.
func _grip_report(model: Node3D) -> Vector2:
	_set_pose("rest", 0.0)
	var shapes := HandProbe.shapes_of(model)
	var deepest := 0.0
	var nearest := INF
	var arms: Array[ViewmodelArm] = [_vm.get_right_arm()]
	if _vm.profile.two_handed:
		arms.append(_vm.get_left_arm())
	for arm: ViewmodelArm in arms:
		var to_item := model.global_transform.affine_inverse() * arm.global_transform
		for v: Vector3 in HandProbe.skinned(arm)[0]:
			if v.z > 0.07:
				continue
			for s: Array in shapes:
				var d := HandProbe.depth(s[1], s[2], (s[0] as Transform3D).affine_inverse() * (to_item * v))
				deepest = maxf(deepest, d)
				nearest = minf(nearest, maxf(-d, 0.0))
	return Vector2(deepest, nearest)
