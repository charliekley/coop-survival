class_name AstronautModel
extends Node3D
## Third-person astronaut for OTHER players (the local player never sees its own body): the TRELLIS
## spacesuit (assets/models/player/suit.glb, rigged by tools/blender/suit_rig.py) drawn with
## game/player/suit.gdshader, whose orange accent bands take the owner's chosen suit colour.
## Animated in code on the skeleton: arms lowered from the model's A-pose, walk cycle (legs, knees,
## arm swing, hip drop so the stance foot stays on the ground), idle breathing, look pitch on the head
## and chest, the right arm raised while something is held. Held items attach to `get_hand()`, which
## follows the Grip_R bone in the right palm.

const MODEL_PATH := "res://assets/models/player/suit.glb"
const MASK_PATH := "res://assets/models/player/suit_mask.png"
const SHADER_PATH := "res://game/player/suit.gdshader"
## Kept for callers that colour things by player key alone (beacons); players pick from SuitPalette.
const SUIT_COLORS: Array[Color] = SuitPalette.COLORS
## Hips above the soles when seated: put the avatar this far below the cushion. Thighs and shins bend by
## these angles (radians); the arms reach for the bar.
const SEAT_HEIGHT := 0.86
const SEAT_THIGH := 1.42
const SEAT_KNEE := 1.25
const SEAT_ARMS := 0.95
const FLAME := Color(0.45, 0.85, 1.0)
const BONES: PackedStringArray = [
	"Hips", "Spine", "Chest", "Neck", "Head", "Shoulder_L", "Shoulder_R", "UpperArm_L", "UpperArm_R",
	"LowerArm_L", "LowerArm_R", "Hand_L", "Hand_R", "UpperLeg_L", "UpperLeg_R", "LowerLeg_L", "LowerLeg_R",
	"Foot_L", "Foot_R", "Grip_R",
]

@export_group("Walk")
## Leg swing at full walk (radians) and the knee bend while a leg swings through.
@export var limb_swing: float = 0.42
@export var knee_bend: float = 0.55
@export var arm_swing: float = 0.4
## Elbow bend at rest and extra bend at the front of the arm swing (radians).
@export var elbow_rest: float = 0.15
@export var elbow_swing: float = 0.2
## Upper-leg length used to drop the hips while both legs are spread (keeps the feet on the ground).
@export var leg_length: float = 0.75
@export_group("Pose")
## How far the arms come down from the model's A-pose towards the body (radians).
@export var arm_lower: float = 0.5
## Right arm raised forward (radians) while something is held, and the share of the walk swing it keeps.
@export var hold_arm_raise: float = 0.85
@export var hold_swing_scale: float = 0.25
@export var hold_elbow_bend: float = 0.3
## Look pitch shared between head and chest, and its limit.
@export var head_pitch_share: float = 0.65
@export var chest_pitch_share: float = 0.3
@export var max_pitch: float = 0.9
@export_group("Use")
## Third-person use animations of the right arm (what other players see), keyed by ViewmodelProfile
## `avatar_anim`. Swings ("strike", "slash", "consume") are keyframes over the swing's progress 0..1,
## flat floats of (time, arm raise, elbow bend, sideways sweep) in radians. Poses held while the tool
## works ("hold") are one (raise, elbow, sweep) triple the arm blends to, with a small tremor.
@export var use_swings: Dictionary = {
	"strike": PackedFloat32Array([0.0, 0.85, 0.3, 0.0, 0.42, 2.75, 0.55, 0.0, 0.55, 0.5, 0.1, 0.0, 0.75, 0.35, 0.15, 0.0, 1.0, 0.85, 0.3, 0.0]),
	"slash": PackedFloat32Array([0.0, 0.85, 0.3, 0.0, 0.3, 1.9, 0.6, -0.6, 0.55, 1.25, 0.1, 0.75, 0.75, 1.0, 0.2, 0.6, 1.0, 0.85, 0.3, 0.0]),
	"consume": PackedFloat32Array([0.0, 0.85, 0.3, 0.0, 0.4, 1.25, 2.1, 0.0, 0.7, 1.25, 2.1, 0.0, 1.0, 0.85, 0.3, 0.0]),
}
@export var use_holds: Dictionary = {"hold": Vector3(1.4, 0.12, 0.0)}
@export var use_blend_speed: float = 8.0
@export var use_tremor: float = 0.025
@export var use_tremor_rate: float = 14.0
@export_group("Breathing")
@export var breath_rate: float = 1.6
@export var breath_angle: float = 0.025
@export_group("Thrusters")
## Under the backpack, in avatar space, and the spacing of the two flames.
@export var flame_origin: Vector3 = Vector3(0.0, 0.78, 0.22)
@export var flame_spacing: float = 0.1
@export var flame_length: float = 0.4
@export var flame_radius: float = 0.07

var suit_color_id: String = SuitPalette.DEFAULT_ID
var suit_color: Color = SuitPalette.color(SuitPalette.DEFAULT_ID)
var _model: Node3D
var _skeleton: Skeleton3D
var _material: ShaderMaterial
## bone name -> index, rest local rotation, rest global basis (skeleton space).
var _bone: Dictionary = {}
var _rest_rot: Dictionary = {}
var _rest_basis: Dictionary = {}
var _hips_rest_pos: Vector3 = Vector3.ZERO
var _flames: Array[MeshInstance3D] = []
var _hand: Node3D
var _holding: bool = false
var _grip_tilt: Vector3 = Vector3.ZERO
var _phase: float = 0.0
var _amount: float = 0.0
var _seated: bool = false
var _pitch: float = 0.0
var _applied_pitch: float = 0.0
var _use_kind: String = ""
var _use_progress: float = 0.0
var _use_weight: float = 0.0


## A stable palette colour from a player key (beacons, and avatars before the owner's choice arrives).
static func color_for_key(player_key: String) -> Color:
	return SuitPalette.color(SuitPalette.id_for_key(player_key))


func setup(_player_key: String, color_id: String = SuitPalette.DEFAULT_ID) -> void:
	_build()
	set_suit_color(color_id)
	_apply_pose()


func set_suit_color(color_id: String) -> void:
	suit_color_id = color_id if SuitPalette.is_valid(color_id) else SuitPalette.DEFAULT_ID
	suit_color = SuitPalette.color(suit_color_id)
	if _material != null:
		_material.set_shader_parameter("accent_color", suit_color)


func get_material() -> ShaderMaterial:
	return _material


func get_skeleton() -> Skeleton3D:
	return _skeleton


func _build() -> void:
	var scene := load(MODEL_PATH) as PackedScene
	_model = scene.instantiate() as Node3D
	_model.name = "Suit"
	add_child(_model)
	_skeleton = _model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	for n: String in BONES:
		var i := _skeleton.find_bone(n)
		_bone[n] = i
		_rest_rot[n] = _skeleton.get_bone_rest(i).basis.get_rotation_quaternion()
		_rest_basis[n] = _skeleton.get_bone_global_rest(i).basis.orthonormalized()
	_hips_rest_pos = _skeleton.get_bone_rest(int(_bone["Hips"])).origin
	_material = ShaderMaterial.new()
	_material.shader = load(SHADER_PATH) as Shader
	_material.set_shader_parameter("mask_tex", load(MASK_PATH) as Texture2D)
	_material.set_shader_parameter("accent_reference", SuitPalette.color(SuitPalette.DEFAULT_ID))
	for mi: Node in _model.find_children("*", "MeshInstance3D", true, false):
		var mesh_inst := mi as MeshInstance3D
		var src := mesh_inst.mesh.surface_get_material(0) as StandardMaterial3D
		if src != null:
			_material.set_shader_parameter("albedo_tex", src.albedo_texture)
		mesh_inst.material_override = _material
	# Held items hang off the right palm (positioned from the Grip_R bone each pose update).
	_hand = Node3D.new()
	_hand.name = "HandSocket"
	add_child(_hand)
	for side: float in [-1.0, 1.0]:
		var flame := MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = flame_radius
		cone.bottom_radius = 0.0
		cone.height = flame_length
		flame.mesh = cone
		flame.position = flame_origin + Vector3(side * flame_spacing, -flame_length * 0.5, 0.0)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = FLAME
		flame.material_override = mat
		flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flame.visible = false
		flame.name = "Flame"
		add_child(flame)
		_flames.append(flame)


func set_thrusting(on: bool) -> void:
	for f: MeshInstance3D in _flames:
		f.visible = on


func is_thrusting() -> bool:
	return not _flames.is_empty() and _flames[0].visible


## Sitting in a vehicle: legs forward, both hands on the bar.
func set_seated(on: bool) -> void:
	_seated = on
	_apply_pose()


## Raises the right arm and poses the hand socket for a held item: `grip_tilt` turns the item
## (pointing along -Z, grip at the origin) in the forearm frame, e.g. upright for swung tools.
func set_holding(on: bool, grip_tilt: Vector3 = Vector3.ZERO) -> void:
	_holding = on
	_grip_tilt = grip_tilt
	_apply_pose()


func is_holding() -> bool:
	return _holding


## Where held items attach (the right palm). Null before setup().
func get_hand() -> Node3D:
	return _hand


## Starts/updates a use animation on the right arm: `kind` is a ViewmodelProfile avatar_anim ("" = none),
## `progress` 0..1 through a swing (ignored for held poses). Call once per frame with the frame time.
func set_use(kind: String, progress: float = 0.0, delta: float = 0.0) -> void:
	if kind != "":
		_use_kind = kind
	_use_progress = progress
	var target := 1.0 if kind != "" else 0.0
	_use_weight = move_toward(_use_weight, target, use_blend_speed * delta) if delta > 0.0 else target
	if _use_weight <= 0.0:
		_use_kind = ""
	_apply_pose()


## The use animation currently shown on the arm ("" = none, or fully blended out).
func get_use_kind() -> String:
	return _use_kind if _use_weight > 0.0 else ""


## The arm pose for the running use animation: (raise, elbow, sweep) or Vector3.INF when none.
func _use_pose() -> Vector3:
	if _use_kind == "" or _use_weight <= 0.0:
		return Vector3.INF
	if use_holds.has(_use_kind):
		var h: Vector3 = use_holds[_use_kind]
		var shake := sin(Time.get_ticks_msec() * 0.001 * use_tremor_rate * TAU) * use_tremor
		return Vector3(h.x + shake, h.y, h.z)
	if not use_swings.has(_use_kind):
		return Vector3.INF
	var k: PackedFloat32Array = use_swings[_use_kind]
	var n := k.size() / 4
	var t := clampf(_use_progress, 0.0, 1.0)
	for i in range(1, n):
		if t <= k[i * 4] or i == n - 1:
			var a := (i - 1) * 4
			var b := i * 4
			var f := clampf((t - k[a]) / maxf(k[b] - k[a], 0.0001), 0.0, 1.0)
			f = f * f * (3.0 - 2.0 * f)
			return Vector3(lerpf(k[a + 1], k[b + 1], f), lerpf(k[a + 2], k[b + 2], f), lerpf(k[a + 3], k[b + 3], f))
	return Vector3.INF


## Head tilt applied for the last look pitch (radians, + = looking up).
func get_head_pitch() -> float:
	return _applied_pitch


## phase: walk cycle angle (radians); amount: 0 standing .. 1 walking; pitch: look pitch (radians).
func animate(phase: float, amount: float, pitch: float) -> void:
	_phase = phase
	_amount = amount
	_pitch = pitch
	_apply_pose()


func _apply_pose() -> void:
	if _skeleton == null:
		return
	var s := sin(_phase) * _amount
	var forward_l := maxf(0.0, cos(_phase)) * _amount
	var forward_r := maxf(0.0, -cos(_phase)) * _amount
	var leg := s * limb_swing
	_pose("UpperLeg_L", Basis(Vector3.RIGHT, leg))
	_pose("UpperLeg_R", Basis(Vector3.RIGHT, -leg))
	_pose("LowerLeg_L", Basis(Vector3.RIGHT, -knee_bend * forward_l))
	_pose("LowerLeg_R", Basis(Vector3.RIGHT, -knee_bend * forward_r))
	# Both legs spread equally, so drop the hips by how much the swing lifts a straight leg.
	var drop := leg_length * (1.0 - cos(leg))
	_skeleton.set_bone_pose_position(int(_bone["Hips"]), _hips_rest_pos + Vector3.DOWN * drop)
	if _seated:
		_pose("UpperLeg_L", Basis(Vector3.RIGHT, SEAT_THIGH))
		_pose("UpperLeg_R", Basis(Vector3.RIGHT, SEAT_THIGH))
		_pose("LowerLeg_L", Basis(Vector3.RIGHT, -SEAT_KNEE))
		_pose("LowerLeg_R", Basis(Vector3.RIGHT, -SEAT_KNEE))
	var breath := sin(Time.get_ticks_msec() * 0.001 * breath_rate * TAU) * breath_angle * (1.0 - _amount)
	_applied_pitch = clampf(_pitch, -max_pitch, max_pitch) * head_pitch_share
	var chest_pitch := clampf(_pitch, -max_pitch, max_pitch) * chest_pitch_share
	_pose("Chest", Basis(Vector3.RIGHT, chest_pitch - breath))
	_pose("Head", Basis(Vector3.RIGHT, _applied_pitch))
	_pose("Shoulder_L", Basis(Vector3.BACK, -breath))
	_pose("Shoulder_R", Basis(Vector3.BACK, breath))
	var arm_l := -s * arm_swing
	var arm_r := hold_arm_raise + s * arm_swing * hold_swing_scale if _holding else s * arm_swing
	# Right arm hangs along +X: lowering it is a turn about -Z (about +Z for the left arm).
	if _seated:
		arm_l = SEAT_ARMS
		arm_r = SEAT_ARMS
	_pose("UpperArm_L", Basis(Vector3.RIGHT, arm_l) * Basis(Vector3.BACK, arm_lower))
	var elbow_r := elbow_rest + (hold_elbow_bend if _holding else elbow_swing * maxf(0.0, arm_r))
	var sweep := 0.0
	var use := _use_pose()
	if use.is_finite():
		arm_r = lerpf(arm_r, use.x, _use_weight)
		elbow_r = lerpf(elbow_r, use.y, _use_weight)
		sweep = use.z * _use_weight
	_pose("UpperArm_R", Basis(Vector3.UP, sweep) * Basis(Vector3.RIGHT, arm_r) * Basis(Vector3.BACK, -arm_lower))
	_pose("LowerArm_L", Basis(Vector3.RIGHT, elbow_rest + elbow_swing * maxf(0.0, arm_l)))
	_pose("LowerArm_R", Basis(Vector3.RIGHT, elbow_r))
	_update_hand(arm_r, sweep)


## Sets a bone's pose to its rest turned by `turn`, a rotation given in avatar axes (through the joint).
func _pose(bone_name: String, turn: Basis) -> void:
	var g: Basis = _rest_basis[bone_name]
	var local := Quaternion(g.inverse() * turn * g)
	_skeleton.set_bone_pose_rotation(int(_bone[bone_name]), (_rest_rot[bone_name] as Quaternion) * local)


## The socket sits on the Grip_R bone; its orientation is the arm angle times the grip tilt (the same
## frame the placeholder suit used), so held items keep their pose whatever the bone roll is.
func _update_hand(arm_angle: float, sweep: float = 0.0) -> void:
	var grip := _skeleton_to_self() * _skeleton.get_bone_global_pose(int(_bone["Grip_R"]))
	var turn := Basis(Vector3.UP, sweep) * Basis(Vector3.RIGHT, arm_angle) * Basis.from_euler(Vector3(-hold_arm_raise, 0.0, 0.0) + _grip_tilt)
	_hand.transform = Transform3D(turn, grip.origin)


## The skeleton's transform in avatar space (works before the avatar is in the tree).
func _skeleton_to_self() -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n: Node = _skeleton
	while n != null and n != self:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf
