class_name ViewmodelProfile
extends Resource
## How the first-person hands hold and animate one kind of held item (pickaxe, knife, scanner...).
## Profiles live in data/config/viewmodel.tres; ViewmodelConfig maps items to them.
##
## Frames: the "grip" is the right fist's frame (tools/blender/fp_arms.py): origin in the middle of the
## closed fist, Y along the handle the fingers wrap, +Z back along the forearm, +X the back of the hand.
## Rest and animation offsets place that frame in camera space (metres, radians).

## Profile id (what ViewmodelConfig maps items to).
@export var id: String = ""

@export_group("Grip")
## Where the right fist sits on the item, in the item model's space (the item is mounted by its inverse).
@export var grip: Transform3D = Transform3D.IDENTITY
## Radians added to every finger joint of the right hand (negative opens the fist for bulky items).
@export var finger_curl: float = 0.0
## Camera-space direction from the right wrist back toward the elbow: the forearm bends at the wrist
## (up to ViewmodelConfig.max_wrist_bend) to point this way whatever the use motion does to the fist.
@export var reach: Vector3 = Vector3(0.3, -0.6, 0.75)
## A second hand on the item (pickaxe, drill): the left fist's frame in item space. Each frame the left
## fist turns about its handle axis (and bends at the wrist) so its forearm points along `left_reach`.
@export var two_handed: bool = false
@export var left_grip: Transform3D = Transform3D.IDENTITY
@export var left_finger_curl: float = 0.0
@export var left_reach: Vector3 = Vector3(-0.35, -0.6, 0.7)

## How the item sits in the hand. "" = held by `grip`. "palm" = resting on the open palm, "side" = the
## hand round its side: both are fitted to each item's real shape by tools/fit_grips.tscn.
@export var hold_style: String = ""

@export_group("Avatar")
## What other players see on the third-person suit: "strike" (overhead), "slash", "consume" (to the
## helmet) play once per use; "hold" is held out forward while the tool works; "" shows nothing.
@export var avatar_anim: String = ""

@export_group("Rest")
## The right fist in camera space at rest.
@export var rest_position: Vector3 = Vector3(0.2, -0.2, -0.4)
@export var rest_rotation: Vector3 = Vector3.ZERO

@export_group("Use")
## Plays the use motion on each primary use (tools, generic items) and/or on the Consume key (food).
@export var use_on_primary: bool = true
@export var use_on_consume: bool = false
## Length of one use motion (keep it <= the item's use_interval so repeated uses chain smoothly).
@export var use_time: float = 0.3
## Fraction of use_time at which the effect lands (pick strike, knife slash, food at the visor).
@export_range(0.0, 1.0) var hit_fraction: float = 0.0
## Use motion keys: times (0..1, ascending, first 0 and last 1), offsets added to the rest pose
## (position in camera space, euler rotation about the fist in camera axes), and the ease() curve used
## to reach each key from the previous one (1 linear, >1 ease in, <1 ease out, negative in-out).
@export var key_times: PackedFloat32Array = PackedFloat32Array()
@export var key_positions: PackedVector3Array = PackedVector3Array()
@export var key_rotations: PackedVector3Array = PackedVector3Array()
@export var key_eases: PackedFloat32Array = PackedFloat32Array()

@export_group("Hold")
## Held pose while the primary button is down (drill, scanner) and/or while placing (build tool).
@export var hold_on_primary: bool = false
@export var hold_when_placing: bool = false
@export var hold_position: Vector3 = Vector3.ZERO
@export var hold_rotation: Vector3 = Vector3.ZERO
@export var hold_blend_speed: float = 10.0
## Vibration while held: amplitude (metres / radians) and rate (Hz). Full strength while the tool is
## working on something (scanning, drilling a node), `idle_shake_share` of it otherwise.
@export var shake_position: float = 0.0
@export var shake_rotation: float = 0.0
@export var shake_frequency: float = 10.0
@export_range(0.0, 1.0) var idle_shake_share: float = 0.35
## How much the held pose turns toward the aimed point (scanner held up toward its target), max angle.
@export_range(0.0, 1.0) var aim_follow: float = 0.0
@export var aim_follow_max: float = 0.15


## Seconds from the start of a use until its effect lands.
func hit_delay() -> float:
	return use_time * hit_fraction if has_use_motion() else 0.0


func has_use_motion() -> bool:
	return key_times.size() >= 2 and use_time > 0.0


## The use motion offset at `t` (0..1 of use_time): identity outside the motion.
func sample_use(t: float) -> Transform3D:
	if not has_use_motion() or t <= 0.0 or t >= 1.0:
		return Transform3D.IDENTITY
	var n := key_times.size()
	for i in range(1, n):
		if t <= key_times[i] or i == n - 1:
			var span := maxf(key_times[i] - key_times[i - 1], 0.0001)
			var k := clampf((t - key_times[i - 1]) / span, 0.0, 1.0)
			var curve := key_eases[i] if i < key_eases.size() else 1.0
			k = ease(k, curve)
			var pos := _key_vec(key_positions, i - 1).lerp(_key_vec(key_positions, i), k)
			var rot := _key_vec(key_rotations, i - 1).lerp(_key_vec(key_rotations, i), k)
			return Transform3D(Basis.from_euler(rot), pos)
	return Transform3D.IDENTITY


static func _key_vec(arr: PackedVector3Array, i: int) -> Vector3:
	return arr[i] if i < arr.size() else Vector3.ZERO
