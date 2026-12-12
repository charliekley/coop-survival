class_name AstronautModel
extends Node3D
## Procedural third-person astronaut for OTHER players (the local player never sees its own body).
## Chunky stylized suit: helmet with a glowing visor, torso, arms, legs, an O2 backpack with two
## tanks and a chest lamp. Suit colour comes from the player key so friends are easy to tell apart.
## `animate(phase, amount, pitch)` swings arms/legs (walk cycle) and tilts the helmet.

## Suit colours picked by player key (stable across sessions).
const SUIT_COLORS: Array[Color] = [
	Color(0.92, 0.55, 0.18), Color(0.25, 0.7, 0.85), Color(0.85, 0.3, 0.45), Color(0.55, 0.8, 0.3),
	Color(0.75, 0.55, 0.95), Color(0.95, 0.85, 0.3),
]
const TRIM := Color(0.88, 0.9, 0.92)
const DARK := Color(0.22, 0.24, 0.28)
const VISOR := Color(0.2, 0.85, 0.95)
const FLAME := Color(0.45, 0.85, 1.0)
const VISOR_FORWARD := 0.15

@export var limb_swing: float = 0.6
@export var arm_swing: float = 0.45
## Right arm raised forward (radians) while something is held, and the share of the walk swing it keeps.
@export var hold_arm_raise: float = 0.85
@export var hold_swing_scale: float = 0.25

var suit_color: Color = SUIT_COLORS[0]
var _helmet: Node3D
var _arm_l: Node3D
var _arm_r: Node3D
var _leg_l: Node3D
var _leg_r: Node3D
var _flames: Array[MeshInstance3D] = []
var _hand: Node3D
var _holding: bool = false


static func color_for_key(player_key: String) -> Color:
	return SUIT_COLORS[absi(hash(player_key)) % SUIT_COLORS.size()]


func setup(player_key: String) -> void:
	suit_color = color_for_key(player_key)
	_build()


func _build() -> void:
	var suit := _mat(suit_color)
	var trim := _mat(TRIM)
	var dark := _mat(DARK)
	# Legs pivot at the hips, arms at the shoulders, so rotating them swings the limb.
	_leg_l = _pivot(Vector3(-0.15, 0.85, 0.0))
	_capsule(_leg_l, 0.12, 0.8, Vector3(0, -0.4, 0), suit)
	_box(_leg_l, Vector3(0.22, 0.12, 0.32), Vector3(0, -0.8, -0.05), dark)
	_leg_r = _pivot(Vector3(0.15, 0.85, 0.0))
	_capsule(_leg_r, 0.12, 0.8, Vector3(0, -0.4, 0), suit)
	_box(_leg_r, Vector3(0.22, 0.12, 0.32), Vector3(0, -0.8, -0.05), dark)
	_capsule(self, 0.3, 0.75, Vector3(0, 1.15, 0), suit)
	_box(self, Vector3(0.5, 0.1, 0.36), Vector3(0, 0.9, 0), trim)  # belt
	_box(self, Vector3(0.28, 0.16, 0.06), Vector3(0, 1.25, -0.28), trim)  # chest panel
	var lamp := _box(self, Vector3(0.08, 0.05, 0.03), Vector3(0.09, 1.3, -0.31), _mat(VISOR, true))
	lamp.name = "ChestLamp"
	_arm_l = _pivot(Vector3(-0.38, 1.4, 0.0))
	_capsule(_arm_l, 0.09, 0.62, Vector3(0, -0.3, 0), suit)
	_sphere(_arm_l, 0.1, Vector3(0, -0.62, 0), trim)
	_arm_r = _pivot(Vector3(0.38, 1.4, 0.0))
	_capsule(_arm_r, 0.09, 0.62, Vector3(0, -0.3, 0), suit)
	_sphere(_arm_r, 0.1, Vector3(0, -0.62, 0), trim)
	# Held items hang off the right glove; the socket counters the arm raise so items keep their pose.
	_hand = _pivot(Vector3(0, -0.62, 0), _arm_r)
	_hand.name = "HandSocket"
	# Backpack with two O2 tanks.
	_box(self, Vector3(0.46, 0.55, 0.2), Vector3(0, 1.2, 0.3), dark)
	for x: float in [-0.12, 0.12]:
		var tank := _capsule(self, 0.08, 0.5, Vector3(x, 1.22, 0.43), trim)
		tank.name = "Tank"
		# Thruster flame under each tank (shown while a thruster pack fires).
		var flame := MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = 0.07
		cone.bottom_radius = 0.0
		cone.height = 0.4
		flame.mesh = cone
		flame.position = Vector3(x, 0.78, 0.43)
		flame.material_override = _mat(FLAME, true)
		flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flame.visible = false
		flame.name = "Flame"
		add_child(flame)
		_flames.append(flame)
	# Helmet pivots at the neck so it can follow the look pitch.
	_helmet = _pivot(Vector3(0, 1.58, 0))
	_sphere(_helmet, 0.26, Vector3(0, 0.16, 0), trim)
	# Far enough forward that the squashed visor pokes out of the helmet shell (it was buried inside).
	var visor := _sphere(_helmet, 0.2, Vector3(0, 0.17, -VISOR_FORWARD), _mat(VISOR, true))
	visor.scale = Vector3(1.0, 0.75, 0.75)
	visor.name = "Visor"
	_box(_helmet, Vector3(0.04, 0.16, 0.04), Vector3(0.18, 0.42, 0.05), dark)  # antenna


func set_thrusting(on: bool) -> void:
	for f: MeshInstance3D in _flames:
		f.visible = on


## Raises the right arm and poses the hand socket for a held item: `grip_tilt` turns the item
## (pointing along -Z, grip at the origin) in the forearm frame, e.g. upright for swung tools.
func set_holding(on: bool, grip_tilt: Vector3 = Vector3.ZERO) -> void:
	_holding = on
	if _hand == null:
		return
	_hand.rotation = Vector3(-hold_arm_raise, 0.0, 0.0) + grip_tilt
	_arm_r.rotation.x = hold_arm_raise if on else 0.0


func is_holding() -> bool:
	return _holding


## Where held items attach (end of the right arm). Null before setup().
func get_hand() -> Node3D:
	return _hand


func is_thrusting() -> bool:
	return not _flames.is_empty() and _flames[0].visible


## phase: walk cycle angle (radians); amount: 0 standing .. 1 walking; pitch: look pitch (radians).
func animate(phase: float, amount: float, pitch: float) -> void:
	if _leg_l == null:
		return
	var s := sin(phase) * amount
	_leg_l.rotation.x = s * limb_swing
	_leg_r.rotation.x = -s * limb_swing
	_arm_l.rotation.x = -s * arm_swing
	_arm_r.rotation.x = hold_arm_raise + s * arm_swing * hold_swing_scale if _holding else s * arm_swing
	_helmet.rotation.x = clampf(pitch, -0.6, 0.6)


func get_helmet() -> Node3D:
	return _helmet


func _pivot(pos: Vector3, parent: Node3D = null) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	(parent if parent != null else self).add_child(n)
	return n


func _capsule(parent: Node3D, radius: float, height: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var c := CapsuleMesh.new()
	c.radius = radius
	c.height = maxf(height, radius * 2.0)
	c.radial_segments = 10
	c.rings = 3
	return _add(parent, c, pos, mat)


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	return _add(parent, b, pos, mat)


func _sphere(parent: Node3D, radius: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var s := SphereMesh.new()
	s.radius = radius
	s.height = radius * 2.0
	s.radial_segments = 12
	s.rings = 6
	return _add(parent, s, pos, mat)


func _add(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.position = pos
	m.material_override = mat
	parent.add_child(m)
	return m


func _mat(color: Color, glow: bool = false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.55
	if glow:
		mat.metallic = 0.5
		mat.roughness = 0.15
		mat.emission_enabled = true
		mat.emission = color * 0.6
	return mat
