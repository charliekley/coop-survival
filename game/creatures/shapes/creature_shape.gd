class_name CreatureShape
extends RefCounted
## A procedural placeholder body for one creature kind (presentation only). `CreatureVisuals` builds one
## under its root and calls `animate` every frame with the replicated anim. Forward is -Z; the root origin
## is the creature's position (body centre at its hover height, ground level for hover 0).

const FLASH_COLOR := Color(1.0, 0.25, 0.2)
const FLASH_ENERGY: float = 2.0
const DEATH_TILT: float = 1.4

var root: Node3D
var phase: float = 0.0
## Non-emissive body materials: the hit flash tints them.
var body_mats: Array[StandardMaterial3D] = []


func build(parent: Node3D, phase_seed: float) -> void:
	root = parent
	phase = phase_seed
	_build()


func _build() -> void:
	pass


## t: seconds; anim: CreatureAI.Anim; night 0..1; flash 0..1; death 0..1; delta: frame time.
func animate(_t: float, _anim: int, _night: float, _flash: float, _death: float, _delta: float) -> void:
	pass


func mat(color: Color, emissive: bool = false, energy: float = 1.0, alpha: bool = false, body: bool = true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.75
	if alpha:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if emissive:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = energy
	elif body:
		body_mats.append(m)
	return m


func mesh(parent: Node3D, m: Mesh, material: Material, pos: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = material
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi


func pivot(parent: Node3D, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	parent.add_child(n)
	return n


static func sphere(radius: float, segments: int = 12) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = radius
	s.height = radius * 2.0
	s.radial_segments = segments
	s.rings = maxi(4, segments / 2)
	return s


static func cylinder(top: float, bottom: float, height: float, segments: int = 8) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = height
	c.radial_segments = segments
	c.rings = 1
	return c


static func box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


## Frame-rate independent approach of `current` to `target` at `rate` per second.
static func smooth(current: float, target: float, rate: float, delta: float) -> float:
	return lerpf(current, target, 1.0 - exp(-rate * delta))


func flash_bodies(flash: float) -> void:
	for m in body_mats:
		m.emission_enabled = flash > 0.01
		m.emission = FLASH_COLOR
		m.emission_energy_multiplier = flash * FLASH_ENERGY


## The default death: tip over and shrink away.
func tip_over(death: float, base_scale: Vector3 = Vector3.ONE) -> void:
	if death > 0.0:
		root.rotation.z = death * DEATH_TILT
		root.scale = base_scale * maxf(0.05, 1.0 - death)
