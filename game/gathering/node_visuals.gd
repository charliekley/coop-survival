class_name NodeVisuals
extends RefCounted
## Visuals for resource nodes: the Blender model `<GatherConfig.model_dir><id>.glb` when there is one
## (variants picked per node, drawn with the flora shader so they share the world's bioluminescence),
## else procedural placeholders built from primitive meshes in a palette derived from
## ResourceNodeDef.color. One instance per GatherService caches meshes and materials.
## Models are authored at roughly 1 m scale; the ResourceNode applies the per-node scale.

## Child of a node visual that takes over from "Model" in the distance.
const FAR_MODEL: String = "Far"
## Seam tint, translucency styling and residual heat.
const MINERALS := {
	"copper_vein":[Color("42c79f"),.22,0.0],
	"iron_vein":[Color("db7442"),.0,0.0],
	"titanium_seam":[Color("86bafa"),.08,0.0],
	"quartz_outcrop":[Color("a6d9ff"),1.0,0.0],
	"glow_crystal_node":[Color("51f8e6"),1.0,.25],
	"lithium_salt_crust":[Color("ef99bc"),.86,0.0],
	"sulfur_crust":[Color("eabb36"),.47,0.0],
	"magmatite_vein":[Color("ff5819"),.04,1.0],
	"umbral_vein":[Color("9874ea"),.63,.19],
}
var _meshes: Dictionary = {}
var _materials: Dictionary = {}
## node id -> Array[Mesh] (empty = no model, use the procedural look).
var _models: Dictionary = {}
## node id -> Array[Mesh] of the simple far meshes.
var _far: Dictionary = {}
## node id -> ShaderMaterial of its model.
var _model_mats: Dictionary = {}
var _config: GatherConfig
var _night_glow: float = 0.0


func set_config(config: GatherConfig) -> void:
	_config = config


## True when `id` has a Blender model.
func has_model(id: String) -> bool:
	return not _model_meshes(id).is_empty()


## Night-time bioluminescence 0..1 of every node model (GameEnvironment.night_glow_changed).
func set_night_glow(amount: float) -> void:
	_night_glow = amount
	for m: ShaderMaterial in _model_mats.values():
		m.set_shader_parameter("glow", amount)


## Shader materials of the node models built so far (they share the flora shader's heartbeat uniforms).
func get_model_materials() -> Array[ShaderMaterial]:
	var out: Array[ShaderMaterial] = []
	for m: ShaderMaterial in _model_mats.values():
		out.append(m)
	return out


## Build the visual for `def`. `rng` supplies deterministic per-node variation.
func build(def: ResourceNodeDef, rng: RandomNumberGenerator) -> Node3D:
	if def.placement == CacheVisual.PLACEMENT:
		return CacheVisual.new(def)
	var root := Node3D.new()
	root.name = "Visual"
	var models := _model_meshes(def.id)
	if not models.is_empty():
		var mi := MeshInstance3D.new()
		mi.name = "Model"
		var variant := rng.randi() % models.size()
		mi.mesh = models[variant]
		mi.material_override = _model_material(def.id)
		root.add_child(mi)
		var far := _far_meshes(def.id)
		if variant < far.size():
			var fi := MeshInstance3D.new()
			fi.name = FAR_MODEL
			fi.mesh = far[variant]
			fi.material_override = mi.material_override
			fi.visible = false  # ResourceNode.set_draw_distance shows it past far_model_distance
			root.add_child(fi)
		return root
	match def.id:
		"fiber_plant": _fiber(root, def, rng)
		"resin_pod": _resin(root, def, rng)
		"water_bulb_plant": _bulb(root, def, rng)
		"mender_frond": _frond(root, def, rng)
		"loose_stones": _stones(root, def, rng)
		"rock": _rock(root, def, rng, 1.0)
		"copper_vein", "iron_vein": _ore(root, def, rng)
		"crash_debris": _debris(root, def, rng)
		"glow_crystal_node", "quartz_outcrop", "tender_relic_node": _crystals(root, def, rng)
		"titanium_seam", "magmatite_vein", "umbral_vein", "sulfur_crust", "lithium_salt_crust": _ore(root, def, rng)
		"spore_shroom", "lumen_cap_patch": _bulb(root, def, rng)
		_: _generic(root, def)
	return root


## (radius, height) of the collision cylinder before node scale.
func collision_size(def: ResourceNodeDef) -> Vector2:
	match def.placement:
		"flora": return Vector2(0.35, 1.0)
		"debris": return Vector2(0.9, 0.8)
		CacheVisual.PLACEMENT: return CacheVisual.COLLISION
		"ore": return Vector2(0.85, 1.0)
		"cave": return Vector2(0.7, 1.0)
		_: return Vector2(0.75, 0.8)


## Large solid nodes also collide with players (physics layer 1).
func is_solid(def: ResourceNodeDef) -> bool:
	return def.placement != "flora"


# --- Models ---------------------------------------------------------------------------------------

func _model_meshes(id: String) -> Array[Mesh]:
	if _models.has(id):
		return _models[id]
	var list: Array[Mesh] = []
	if _config != null and not _config.model_dir.is_empty():
		list = FloraScatter.load_model_meshes(_config.model_dir.path_join(id + ".glb"))
	_models[id] = list
	return list


## Simple far meshes of `id`, one per variant (empty = the model has none).
func _far_meshes(id: String) -> Array[Mesh]:
	if not _far.has(id):
		_far[id] = FloraScatter.load_model_meshes(_config.model_dir.path_join(id + ".glb"), FloraScatter.FAR_PREFIX)
	return _far[id]


func _model_material(id: String) -> ShaderMaterial:
	if _model_mats.has(id):
		return _model_mats[id]
	var m := ShaderMaterial.new()
	if MINERALS.has(id):
		var spec: Array = MINERALS[id]
		m.shader = load("res://game/gathering/mineral.gdshader") as Shader
		m.set_shader_parameter("grain_map",PropModel._noise_texture())
		m.set_shader_parameter("seam_color",spec[0])
		m.set_shader_parameter("crystal",spec[1])
		m.set_shader_parameter("warmth",spec[2])
	else:
		m.shader = load(EnvMaterials.FLORA_SHADER) as Shader
		m.set_shader_parameter("sway",0.0)
		m.set_shader_parameter("hue_variation",0.0)
		m.set_shader_parameter("detail_noise", PropModel._noise_texture())
		m.set_shader_parameter("mottle", EnvMaterials.PLANT_MOTTLE)
		if _config.model_plants.has(id):
			m.set_shader_parameter("line_depth", EnvMaterials.PLANT_LINE_DEPTH)
			m.set_shader_parameter("soft_light", EnvMaterials.PLANT_SOFT_LIGHT)
	m.set_shader_parameter("glow", _night_glow)
	m.set_shader_parameter("glow_floor", float(_config.model_glow_floor.get(id, _config.model_glow_floor_default)))
	m.set_shader_parameter("roughness", float(_config.model_roughness.get(id, _config.model_roughness_default)))
	var extra: Dictionary = _config.model_shader_params.get(id, {})
	for k: String in extra:
		m.set_shader_parameter(k, extra[k])
	_model_mats[id] = m
	return m


# --- Primitive helpers ----------------------------------------------------------------------------

func _mesh(kind: String) -> Mesh:
	if _meshes.has(kind):
		return _meshes[kind]
	var m: Mesh
	match kind:
		"sphere":
			var s := SphereMesh.new()
			s.radius = 0.5
			s.height = 1.0
			s.radial_segments = 8
			s.rings = 4
			m = s
		"smooth_sphere":
			var s := SphereMesh.new()
			s.radius = 0.5
			s.height = 1.0
			s.radial_segments = 16
			s.rings = 8
			m = s
		"box":
			m = BoxMesh.new()
		"cylinder":
			var c := CylinderMesh.new()
			c.top_radius = 0.5
			c.bottom_radius = 0.5
			c.height = 1.0
			c.radial_segments = 8
			m = c
		"cone":
			var c := CylinderMesh.new()
			c.top_radius = 0.0
			c.bottom_radius = 0.5
			c.height = 1.0
			c.radial_segments = 5
			c.rings = 1
			m = c
		_:
			m = BoxMesh.new()
	_meshes[kind] = m
	return m


func _mat(key: String, color: Color, rough: float = 0.8, metallic: float = 0.0, emission: float = 0.0, alpha: float = 1.0) -> StandardMaterial3D:
	var k := "%s|%s|%s" % [key, color.to_html(true), rough]
	if _materials.has(k):
		return _materials[k]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color, alpha)
	m.roughness = rough
	m.metallic = metallic
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_materials[k] = m
	return m


func _part(parent: Node3D, kind: String, mat: Material, pos: Vector3, size: Vector3, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh(kind)
	mi.material_override = mat
	mi.position = pos
	mi.scale = size
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


func _shade(c: Color, rng: RandomNumberGenerator, amount: float = 0.12) -> Color:
	return c.lightened(rng.randf_range(-amount, amount)) if rng.randf() > 0.5 else c.darkened(rng.randf_range(0.0, amount))


# --- Per-type models ------------------------------------------------------------------------------

func _fiber(root: Node3D, def: ResourceNodeDef, rng: RandomNumberGenerator) -> void:
	var leaves := rng.randi_range(5, 7)
	for i in leaves:
		var h := rng.randf_range(0.8, 1.4)
		var ang := TAU * float(i) / float(leaves) + rng.randf_range(-0.3, 0.3)
		var tilt := rng.randf_range(8.0, 28.0)
		var c := _shade(def.color, rng, 0.1)
		var leaf := Node3D.new()
		root.add_child(leaf)
		leaf.rotation = Vector3(0, ang, 0)
		_part(leaf, "cone", _mat("fiber", c, 0.7), Vector3(0, h * 0.5, 0), Vector3(0.16, h, 0.05), Vector3(tilt, 0, 0))
	_part(root, "sphere", _mat("fiber_base", def.color.darkened(0.35)), Vector3(0, 0.05, 0), Vector3(0.3, 0.15, 0.3))


func _resin(root: Node3D, def: ResourceNodeDef, rng: RandomNumberGenerator) -> void:
	var stalk := Color(0.35, 0.45, 0.2)
	var h := rng.randf_range(0.45, 0.65)
	_part(root, "cylinder", _mat("stalk", stalk), Vector3(0, h * 0.5, 0), Vector3(0.08, h, 0.08))
	_part(root, "smooth_sphere", _mat("resin", def.color, 0.15, 0.1, 0.25), Vector3(0, h + 0.2, 0), Vector3(0.5, 0.55, 0.5))
	_part(root, "smooth_sphere", _mat("resin_hi", Color(1, 0.9, 0.6), 0.1, 0.0, 0.5), Vector3(-0.1, h + 0.3, 0.12), Vector3(0.1, 0.08, 0.08))
	for i in 3:
		var a := TAU * float(i) / 3.0 + rng.randf()
		_part(root, "cone", _mat("stalk", stalk), Vector3(cos(a) * 0.15, 0.15, sin(a) * 0.15), Vector3(0.1, 0.4, 0.04), Vector3(20, -rad_to_deg(a), 0))


func _bulb(root: Node3D, def: ResourceNodeDef, rng: RandomNumberGenerator) -> void:
	var h := rng.randf_range(0.5, 0.8)
	_part(root, "cylinder", _mat("bulb_stalk", Color(0.3, 0.5, 0.35)), Vector3(0, h * 0.5, 0), Vector3(0.07, h, 0.07))
	_part(root, "smooth_sphere", _mat("bulb", def.color, 0.1, 0.0, 0.15, 0.55), Vector3(0, h + 0.22, 0), Vector3(0.5, 0.58, 0.5))
	_part(root, "smooth_sphere", _mat("bulb_core", def.color.lightened(0.4), 0.2, 0.0, 0.8), Vector3(0, h + 0.15, 0), Vector3(0.2, 0.2, 0.2))
	for i in 2:
		var a := PI * float(i) + rng.randf_range(-0.4, 0.4)
		_part(root, "cone", _mat("bulb_stalk", Color(0.3, 0.5, 0.35)), Vector3(cos(a) * 0.12, 0.2, sin(a) * 0.12), Vector3(0.12, 0.45, 0.04), Vector3(25, -rad_to_deg(a), 0))


func _frond(root: Node3D, def: ResourceNodeDef, rng: RandomNumberGenerator) -> void:
	var fronds := rng.randi_range(4, 6)
	for i in fronds:
		var ang := TAU * float(i) / float(fronds) + rng.randf_range(-0.2, 0.2)
		var h := rng.randf_range(0.9, 1.4)
		var holder := Node3D.new()
		root.add_child(holder)
		holder.rotation = Vector3(0, ang, 0)
		var mat := _mat("frond", _shade(def.color, rng, 0.05), 0.5, 0.0, 0.7)
		_part(holder, "box", mat, Vector3(0, h * 0.5, 0.05), Vector3(0.22, h, 0.02), Vector3(rng.randf_range(12.0, 22.0), 0, 0))
		_part(holder, "box", mat, Vector3(0, h * 0.95, 0.28), Vector3(0.18, h * 0.5, 0.02), Vector3(rng.randf_range(45.0, 65.0), 0, 0))
	_part(root, "smooth_sphere", _mat("frond_glow", Color(0.7, 1.0, 0.8), 0.3, 0.0, 1.2), Vector3(0, 0.12, 0), Vector3(0.15, 0.15, 0.15))


func _stones(root: Node3D, def: ResourceNodeDef, rng: RandomNumberGenerator) -> void:
	for i in rng.randi_range(3, 5):
		var s := rng.randf_range(0.2, 0.38)
		var a := rng.randf() * TAU
		var d := rng.randf_range(0.0, 0.35)
		_part(root, "sphere", _mat("stone", _shade(def.color, rng), 0.95), Vector3(cos(a) * d, s * 0.3, sin(a) * d), Vector3(s * 1.3, s * 0.8, s), Vector3(0, rng.randf() * 360.0, rng.randf_range(-12.0, 12.0)))


func _rock(root: Node3D, def: ResourceNodeDef, rng: RandomNumberGenerator, size_mult: float) -> void:
	var main := rng.randf_range(1.2, 1.6) * size_mult
	_part(root, "sphere", _mat("rock", _shade(def.color, rng), 0.95), Vector3(0, main * 0.3, 0), Vector3(main, main * 0.7, main * 0.85), Vector3(rng.randf_range(-8.0, 8.0), rng.randf() * 360.0, rng.randf_range(-8.0, 8.0)))
	for i in rng.randi_range(1, 2):
		var s := main * rng.randf_range(0.4, 0.6)
		var a := rng.randf() * TAU
		_part(root, "sphere", _mat("rock", _shade(def.color, rng), 0.95), Vector3(cos(a) * main * 0.5, s * 0.25, sin(a) * main * 0.5), Vector3(s, s * 0.7, s * 0.9), Vector3(0, rng.randf() * 360.0, 0))


func _ore(root: Node3D, def: ResourceNodeDef, rng: RandomNumberGenerator) -> void:
	var base := Color(0.32, 0.3, 0.33)
	_part(root, "sphere", _mat("ore_rock", base, 0.95), Vector3(0, 0.3, 0), Vector3(1.3, 0.85, 1.1), Vector3(0, rng.randf() * 360.0, 0))
	for i in rng.randi_range(4, 6):
		var a := rng.randf() * TAU
		var d := rng.randf_range(0.1, 0.5)
		var h := rng.randf_range(0.35, 0.7)
		_part(root, "cone", _mat("ore_crystal", def.color, 0.3, 0.4, 0.6), Vector3(cos(a) * d, 0.5 + h * 0.3, sin(a) * d), Vector3(0.18, h, 0.18), Vector3(rng.randf_range(-25.0, 25.0), rng.randf() * 360.0, rng.randf_range(-25.0, 25.0)))


func _debris(root: Node3D, def: ResourceNodeDef, rng: RandomNumberGenerator) -> void:
	var metal := _mat("debris", def.color, 0.45, 0.8)
	var dark := _mat("debris_dark", def.color.darkened(0.45), 0.6, 0.7)
	_part(root, "box", metal, Vector3(0, 0.45, 0), Vector3(1.5, 0.08, 1.0), Vector3(rng.randf_range(-35.0, 35.0), rng.randf() * 360.0, rng.randf_range(-35.0, 35.0)))
	_part(root, "box", dark, Vector3(rng.randf_range(-0.4, 0.4), 0.3, rng.randf_range(-0.4, 0.4)), Vector3(0.9, 0.07, 0.6), Vector3(rng.randf_range(-60.0, 60.0), rng.randf() * 360.0, 20.0))
	_part(root, "cylinder", dark, Vector3(0.3, 0.2, -0.2), Vector3(0.12, 1.1, 0.12), Vector3(80.0, rng.randf() * 360.0, 0))
	_part(root, "box", metal, Vector3(-0.35, 0.15, 0.3), Vector3(0.4, 0.3, 0.4), Vector3(0, rng.randf() * 90.0, 0))


func _crystals(root: Node3D, def: ResourceNodeDef, rng: RandomNumberGenerator) -> void:
	_part(root, "sphere", _mat("cave_rock", Color(0.25, 0.22, 0.3), 0.95), Vector3(0, 0.15, 0), Vector3(1.0, 0.4, 0.9))
	for i in rng.randi_range(5, 7):
		var a := rng.randf() * TAU
		var d := rng.randf_range(0.0, 0.4)
		var h := rng.randf_range(0.5, 1.2)
		_part(root, "cone", _mat("crystal", _shade(def.color, rng, 0.08), 0.15, 0.2, 1.4), Vector3(cos(a) * d, 0.2 + h * 0.5, sin(a) * d), Vector3(0.2, h, 0.2), Vector3(rng.randf_range(-20.0, 20.0), rng.randf() * 360.0, rng.randf_range(-20.0, 20.0)))


func _generic(root: Node3D, def: ResourceNodeDef) -> void:
	_part(root, "box", _mat("generic", def.color), Vector3(0, 0.4, 0), Vector3(0.8, 0.8, 0.8))
