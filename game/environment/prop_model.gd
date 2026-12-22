class_name PropModel
extends Node3D
## Draws one mesh of a hard-surface prop model (tools/blender/pod.py, wreckage.py) with the shared prop
## shader. Use it as a child of a piece scene (the pod fixtures) or through the static helpers
## (PoiBuilder). Nothing is drawn headless or when the world turned visuals off.
##
## Model contract: .glb objects drawn with prop.gdshader (COLOR = sRGB albedo x AO, alpha = glow; UV =
## roughness, metallic; UV2.x = weathering). An object named "Collision" is collision only and an object
## named "Glass" is drawn with the glass material.

const SHADER: String = "res://game/environment/shaders/prop.gdshader"
const COLLISION_MESH: String = "Collision"
const GLASS_MESH: String = "Glass"
## Instance shader parameter: height of the model origin above the ground (for the scorch line).
const GROUND_OFFSET_PARAM: String = "ground_offset"
const NOISE_SIZE: int = 256
const NOISE_FREQUENCY: float = 0.05
const NOISE_OCTAVES: int = 4
const GLASS_COLOR: Color = Color(0.55, 0.75, 0.8, 0.28)
const GLASS_ROUGHNESS: float = 0.05

## res:// path of the .glb.
@export_file("*.glb") var model_path: String = ""
## Object to draw ("" = the first one that is not collision or glass).
@export var mesh_name: String = ""
## How much world-space scorch the prop shader adds (0 = clean indoor fixture .. 1 = default).
@export_range(0.0, 1.0) var scorch_scale: float = 1.0

## Share of the glow left when a machine is switched off (screens still show a faint reflection).
const UNLIT_GLOW: float = 0.04

static var _materials: Dictionary = {}
static var _glass: StandardMaterial3D
static var _noise: Texture2D
static var _cache: Dictionary = {}
## How dark it is outside (0 day .. 1 night), for materials made later.
static var _night: float = 0.0

var _mesh: MeshInstance3D


func _ready() -> void:
	var w := World.of(self)
	if DisplayServer.get_name() == "headless" or (w != null and not w.wants_visuals()):
		return
	var meshes := load_meshes(model_path)
	var mesh: Mesh = meshes.get(mesh_name) if mesh_name != "" else null
	if mesh == null:
		for k: String in meshes:
			if k != COLLISION_MESH and k != GLASS_MESH:
				mesh = meshes[k]
				break
	if mesh == null:
		push_warning("PropModel: no mesh '%s' in %s" % [mesh_name, model_path])
		return
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = mesh
	mi.material_override = glass_material() if mesh_name == GLASS_MESH else material(scorch_scale)
	add_child(mi)
	_mesh = mi


## Lights and screens on or off (machines call this when their power comes and goes). Swaps between two
## shared materials, so it costs nothing per frame.
func set_lit(lit: bool) -> void:
	if _mesh != null and mesh_name != GLASS_MESH:
		_mesh.material_override = material(scorch_scale, lit)


## Object name -> Mesh of every MeshInstance3D in the .glb (cached; empty if the file is missing).
static func load_meshes(path: String) -> Dictionary:
	if _cache.has(path):
		return _cache[path]
	var out: Dictionary = {}
	if path.is_empty() or not ResourceLoader.exists(path):
		return out
	var scene := load(path) as PackedScene
	if scene == null:
		return out
	var root := scene.instantiate()
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		out[str(n.name)] = (n as MeshInstance3D).mesh
	root.free()
	_cache[path] = out
	return out


## Adds one mesh of a model to `parent` (pieces that build their visuals in code). `mat` null = the prop
## material. Returns null when the mesh is missing.
static func add_part(parent: Node3D, path: String, part_name: String, at: Vector3 = Vector3.ZERO, mat: Material = null,
		scorch: float = 0.15) -> MeshInstance3D:
	var mesh: Mesh = load_meshes(path).get(part_name)
	if mesh == null:
		push_warning("PropModel: no mesh '%s' in %s" % [part_name, path])
		return null
	var mi := MeshInstance3D.new()
	mi.name = part_name
	mi.mesh = mesh
	mi.material_override = mat if mat != null else material(scorch)
	mi.position = at
	parent.add_child(mi)
	return mi


## Trimesh collision from the model's "Collision" object (null if it has none).
static func collision_shape(path: String) -> ConcavePolygonShape3D:
	var mesh: Mesh = load_meshes(path).get(COLLISION_MESH)
	if mesh == null:
		return null
	var shape := mesh.create_trimesh_shape()
	shape.backface_collision = true
	return shape


## Shared prop material for this scorch scale (`lit` false = lights and screens off).
static func material(scorch: float = 1.0, lit: bool = true) -> ShaderMaterial:
	var key := Vector2(scorch, 1.0 if lit else 0.0)
	if _materials.has(key):
		return _materials[key]
	var m := ShaderMaterial.new()
	m.shader = load(SHADER) as Shader
	m.set_shader_parameter("detail_noise", _noise_texture())
	m.set_shader_parameter("scorch_strength", _default("scorch_strength") * scorch)
	if not lit:
		m.set_shader_parameter("glow", UNLIT_GLOW)
	m.set_shader_parameter("night", _night)
	_materials[key] = m
	return m


## Night 0..1: the daylight shade lift of pale hulls fades out (EnvMaterials).
static func set_night(amount: float) -> void:
	_night = amount
	for m: ShaderMaterial in _materials.values():
		m.set_shader_parameter("night", amount)


static func glass_material() -> StandardMaterial3D:
	if _glass == null:
		_glass = StandardMaterial3D.new()
		_glass.albedo_color = GLASS_COLOR
		_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glass.roughness = GLASS_ROUGHNESS
		_glass.metallic_specular = 1.0
		_glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _glass


static func _default(param: String) -> float:
	var value: Variant = RenderingServer.shader_get_parameter_default((load(SHADER) as Shader).get_rid(), param)
	return float(value) if value != null else 0.0  # null without a renderer (headless)


static func _noise_texture() -> Texture2D:
	if _noise != null:
		return _noise
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.fractal_octaves = NOISE_OCTAVES
	n.frequency = NOISE_FREQUENCY
	var img := n.get_seamless_image(NOISE_SIZE, NOISE_SIZE)
	img.generate_mipmaps()
	_noise = ImageTexture.create_from_image(img)
	return _noise


static func clear_cache() -> void:
	_materials.clear()
	_glass = null
	_noise = null
	_night = 0.0
	_cache.clear()
