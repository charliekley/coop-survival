class_name CreatureShape
extends RefCounted
## The body of one creature kind (presentation only). `CreatureVisuals` builds one under its root and
## calls `animate` every frame with the replicated anim. Forward is -Z; the root origin is the creature's
## position (body centre at its hover height, ground level for hover 0).
## With a model (`CreatureModel`, see its contract) the shape binds the model's named parts in
## `_bind_model()`; without one it builds its procedural placeholder in `_build()`. Both fill the same
## pivots, so one `animate()` drives either. Each subclass lists its part names at the top.

const FLASH_COLOR := Color(1.0, 0.25, 0.2)
const FLASH_ENERGY: float = 2.0
const DEATH_TILT: float = 1.4
## Death timeline (0..1 of the creature's death_time): collapsed by this point ...
const DEATH_COLLAPSE_END: float = 0.4
## ... lies still, then sinks out of sight from here on.
const DEATH_SINK_START: float = 0.8
## Share of the hover height a dying creature falls (the body ends up resting on the ground).
const DEATH_DROP_FRAC: float = 0.8
const DEATH_SINK_DEPTH: float = 0.6
const DEATH_MIN_SCALE: float = 0.4

var root: Node3D
var phase: float = 0.0
## Non-emissive body materials: the hit flash tints them.
var body_mats: Array[StandardMaterial3D] = []
## The loaded model, or null for the procedural placeholder.
var model: CreatureModel
## Body-centre height above the ground (the def's params.hover), so a death can drop to the ground.
var hover: float = 0.0
var _alive_y: float = 0.0


## model_path: a .glb following the CreatureModel contract ("" or missing = procedural placeholder).
func build(parent: Node3D, phase_seed: float, model_path: String = "") -> void:
	root = parent
	phase = phase_seed
	model = CreatureModel.load_model(model_path)
	if model != null:
		root.add_child(model.root)
		_bind_model()
	else:
		_build()


func has_model() -> bool:
	return model != null


## The creature's environment (client visuals; GameEnvironment or null), for shapes that borrow its
## materials (the spire mantis disguises itself with the real rock spire's).
func use_environment(_env: Node) -> void:
	pass


## Procedural placeholder.
func _build() -> void:
	pass


## Looks up the model's parts (override; called instead of `_build()` when there is a model).
func _bind_model() -> void:
	pass


## The model part `part_name`, or an empty stand-in pivot under `fallback_parent` (or the model root)
## when the model doesn't have it, so animation code never needs null checks.
func need(part_name: String, fallback_parent: Node3D = null) -> Node3D:
	var n := model.part(part_name)
	if n != null:
		return n
	var stand_in := Node3D.new()
	stand_in.name = part_name
	(fallback_parent if fallback_parent != null else model.root).add_child(stand_in)
	return stand_in


## Model glow: night 0..1 lerps the glowing vertices' energy from `day` to `night_energy`.
func model_glow(night: float, day: float, night_energy: float) -> void:
	if model != null:
		model.set_glow(night, night_energy, day / maxf(night_energy, 0.001))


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
	if model != null:
		model.set_flash(flash)
	for m in body_mats:
		m.emission_enabled = flash > 0.01
		m.emission = FLASH_COLOR
		m.emission_energy_multiplier = flash * FLASH_ENERGY


## The default death: collapse onto its side, falling to the ground (floaters drop from their hover),
## lie still, then sink into the ground just before the body is removed.
func tip_over(death: float, base_scale: Vector3 = Vector3.ONE) -> void:
	if death <= 0.0:
		_alive_y = root.position.y
		return
	var fall := smoothstep(0.0, DEATH_COLLAPSE_END, death)
	var sink := smoothstep(DEATH_SINK_START, 1.0, death)
	root.rotation.z = fall * DEATH_TILT
	root.position.y = _alive_y - hover * DEATH_DROP_FRAC * fall - DEATH_SINK_DEPTH * sink
	root.scale = base_scale * lerpf(1.0, DEATH_MIN_SCALE, sink)
