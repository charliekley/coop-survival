class_name CreatureModel
extends RefCounted
## A creature's imported model (.glb) with named, separately animated parts. Presentation only.
##
## Contract (what any replacement model, hand-made or image-to-3D, must follow):
## - `res://assets/models/creatures/<creature id>.glb`, or the path in the def's `params.model`.
## - Metres, forward -Z, +Y up; the scene origin is the creature node's origin (its body centre at
##   `params.hover` above the ground, so the ground is at y = -hover).
## - Animated parts are nodes with the names the creature's `CreatureShape` lists at the top of its
##   script (Leg0.., Head, Tail...), their origin on the joint. Missing parts are fine: the shape gets
##   an empty stand-in and that part simply doesn't move (a single-mesh model only bobs and sways).
## - Materials: meshes with an albedo texture keep their own (duplicated per creature; the hit flash
##   rides on emission). Otherwise the mesh is drawn with the creature vertex-colour shader: colour =
##   albedo, colour alpha = glow mask. Mesh nodes whose name ends in "_Clear" are drawn translucent.
## Generated (TRELLIS) models are cut into these parts by tools/blender/<kind>_parts.py (drifter, crawler,
## grazer, leviathan) or skinned to a skeleton the shape drives (stalker_rig.py, maw_parts.py); the
## remaining kinds' placeholders come from tools/blender/creatures_models.py.

const MODEL_DIR := "res://assets/models/creatures/%s.glb"
const SHADER := "res://game/creatures/shaders/creature.gdshader"
const CLEAR_SHADER := "res://game/creatures/shaders/creature_clear.gdshader"
const CLEAR_SUFFIX := "_Clear"
const FLASH_COLOR := Color(1.0, 0.25, 0.2)
const FLASH_ENERGY: float = 2.0
## Lowest emission energy of a textured model (keeps the flash maths finite).
const MIN_STD_ENERGY: float = 0.01
## Lowest roughness of a generated model's skin (see fix_generated_surface).
const GENERATED_MIN_ROUGHNESS: float = 0.65

## The instantiated model scene (add it under the creature's visual root).
var root: Node3D
## Vertex-colour materials (opaque, translucent), one pair per creature.
var _mat: ShaderMaterial
var _clear_mat: ShaderMaterial
## Textured materials of a replacement model.
var _std_mats: Array[StandardMaterial3D] = []
## Emission energy of the textured materials (their emission texture is the glow map) and the hit flash.
var _std_energy: float = 1.0
var _flash: float = 0.0


## The model path of a creature (`params.model` overrides the default per-id path).
static func path_for(creature_id: String, params: Dictionary = {}) -> String:
	var custom := str(params.get("model", ""))
	if custom != "":
		return custom
	return MODEL_DIR % creature_id if creature_id != "" else ""


## Loads and instantiates a model; null when the file is missing or not a 3D scene.
static func load_model(path: String) -> CreatureModel:
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	var scene := load(path) as PackedScene
	if scene == null:
		return null
	var node := scene.instantiate()
	if not (node is Node3D):
		node.free()
		return null
	var m := CreatureModel.new()
	m.root = node as Node3D
	m.root.name = "Model"
	m._apply_materials()
	return m


func _apply_materials() -> void:
	# One copy per source material, shared by the parts cut from the same mesh.
	var copies: Dictionary = {}
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		var textured := _textured_material(mi)
		if textured != null:
			if not copies.has(textured):
				var m := textured.duplicate() as StandardMaterial3D
				CreatureModel.fix_generated_surface(m)
				m.emission_enabled = true
				m.emission_operator = BaseMaterial3D.EMISSION_OP_ADD
				m.emission = Color.BLACK
				_std_mats.append(m)
				copies[textured] = m
			mi.material_override = copies[textured]
		elif str(mi.name).ends_with(CLEAR_SUFFIX):
			if _clear_mat == null:
				_clear_mat = _new_material(CLEAR_SHADER)
			mi.material_override = _clear_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			if _mat == null:
				_mat = _new_material(SHADER)
			mi.material_override = _mat


static func _textured_material(mi: MeshInstance3D) -> StandardMaterial3D:
	if mi.mesh == null:
		return null
	for i in mi.mesh.get_surface_count():
		var m := mi.mesh.surface_get_material(i) as StandardMaterial3D
		if m != null and m.albedo_texture != null:
			return m
	return null


## Image-to-3D models import fully metallic, which renders them near-black under the sky light:
## creature skin is a rough dielectric.
static var _hide: NoiseTexture2D


## One mipmapped bump map for the imported UV skins, generated off the render thread.
static func hide_detail() -> NoiseTexture2D:
	if _hide == null:
		var noise := FastNoiseLite.new()
		noise.noise_type = FastNoiseLite.TYPE_CELLULAR
		noise.frequency = 0.29
		noise.fractal_octaves = 2
		_hide = NoiseTexture2D.new()
		_hide.seamless = true
		_hide.as_normal_map = true
		_hide.bump_strength = 1.8
		_hide.noise = noise
	return _hide


static func fix_generated_surface(m: StandardMaterial3D) -> void:
	# Pigment was baked in bind space, including across joints and UV seams.
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = false
	m.rim_enabled = true
	m.rim = 0.39
	m.rim_tint = 0.68
	if m.normal_texture == null and DisplayServer.get_name() != "headless":
		m.normal_texture = hide_detail()
		m.normal_enabled = true
		m.normal_scale = 0.46
	m.metallic = 0.0
	m.metallic_texture = null
	m.roughness = maxf(m.roughness, GENERATED_MIN_ROUGHNESS)


static func _new_material(shader_path: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(shader_path) as Shader
	m.set_shader_parameter("flash_color", FLASH_COLOR)
	return m


## A part by node name, or null.
func part(part_name: String) -> Node3D:
	if root == null:
		return null
	if str(root.name) == part_name:
		return root
	return root.find_child(part_name, true, false) as Node3D


## Parts `<prefix>0`, `<prefix>1`, ... in order, stopping at the first missing index.
func parts(prefix: String) -> Array[Node3D]:
	var out: Array[Node3D] = []
	var i := 0
	while true:
		var n := part("%s%d" % [prefix, i])
		if n == null:
			break
		out.append(n)
		i += 1
	return out


## Glow (night 0..1) and its energy; the day floor is `floor` x energy.
func set_glow(amount: float, energy: float, floor_frac: float = -1.0) -> void:
	for m: ShaderMaterial in _shader_mats():
		m.set_shader_parameter("glow", clampf(amount, 0.0, 1.0))
		m.set_shader_parameter("glow_energy", energy)
		if floor_frac >= 0.0:
			m.set_shader_parameter("glow_floor", floor_frac)
	# Textured models: the emission texture glows from floor x energy (day) to energy (night).
	var lo := energy * maxf(floor_frac, 0.0)
	_std_energy = maxf(lerpf(lo, energy, clampf(amount, 0.0, 1.0)) * 1.18, MIN_STD_ENERGY)
	_apply_std_emission()


## Hit flash 0..1.
func set_flash(amount: float) -> void:
	for m: ShaderMaterial in _shader_mats():
		m.set_shader_parameter("flash", amount * FLASH_ENERGY)
	_flash = amount
	_apply_std_emission()


## Emission (ADD) = (colour + glow texture) x energy, so the flash colour is divided by the energy.
func _apply_std_emission() -> void:
	for m in _std_mats:
		var glows := m.emission_texture != null
		var energy := _std_energy if glows else 1.0
		m.emission_energy_multiplier = energy
		m.emission = FLASH_COLOR * (_flash * FLASH_ENERGY / energy)


## Opacity of the translucent parts (fades a dying drifter).
func set_clear_opacity(amount: float) -> void:
	if _clear_mat != null:
		_clear_mat.set_shader_parameter("opacity", amount)


## Every material this model draws with (tests).
func get_materials() -> Array[Material]:
	var out: Array[Material] = []
	for m in _shader_mats():
		out.append(m)
	for m in _std_mats:
		out.append(m)
	return out


## Triangles across all meshes (tests: the integrated-graphics budget).
func triangle_count() -> int:
	var tris := 0
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(s)
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			tris += (idx.size() if idx.size() > 0 else verts.size()) / 3
	return tris


func _shader_mats() -> Array[ShaderMaterial]:
	var out: Array[ShaderMaterial] = []
	if _mat != null:
		out.append(_mat)
	if _clear_mat != null:
		out.append(_clear_mat)
	return out


static func clear_cache() -> void:
	_hide = null
