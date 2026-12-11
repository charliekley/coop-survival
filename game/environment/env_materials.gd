class_name EnvMaterials
extends RefCounted
## Builds the shared materials of one environment (client only; never created on headless runs).

const TERRAIN_SHADER: String = "res://game/environment/shaders/terrain.gdshader"
## Emission strength of glowing flora (night bloom adds on top; higher reads as neon).
const FLORA_GLOW_ENERGY: float = 1.0
const FLORA_SHADER: String = "res://game/environment/shaders/flora.gdshader"
const SCORCH_SHADER: String = "res://game/environment/shaders/scorch.gdshader"
const ROCK_SHADER: String = "res://game/environment/shaders/rock.gdshader"
const NOISE_SIZE: int = 256
const NOISE_FREQUENCY: float = 0.045
## Black stone of the ancient structures: a dull sheen.
const LANDMARK_ROUGHNESS: float = 0.55
## pulse_time while no heartbeat wave is travelling (far past every envelope).
const IDLE_PULSE_TIME: float = 1000.0

var noise_texture: ImageTexture
var terrain: ShaderMaterial
var scorch: ShaderMaterial
## Rock formations (RockScatter): vertex colours x per-instance biome tint, height strata.
var rock_formation: ShaderMaterial
var stone: ShaderMaterial
var flora: Dictionary = {}
var rock: StandardMaterial3D
var hull: StandardMaterial3D
var pod_shell: StandardMaterial3D
var dark_metal: StandardMaterial3D
var screen_glow: StandardMaterial3D
var warning_glow: StandardMaterial3D
var crystal: StandardMaterial3D

var _flora_shader: Shader
## glow floor -> landmark ShaderMaterial (flora shader, rigid).
var _landmark: Dictionary = {}
## [ShaderMaterial, parameter name] pairs that follow the night glow (pool water, ...).
var _glow_followers: Array[Array] = []
var _night_glow: float = 0.0
## Materials with the heartbeat uniforms (heartbeat.gdshaderinc), all fed one pulse_time.
var _pulse_mats: Array[ShaderMaterial] = []
var _heartbeat: HeartbeatConfig
var _pulse_origin: Vector3 = Vector3.ZERO
var _pulse_time: float = IDLE_PULSE_TIME


func _init(world_seed: int, specs: Array[FloraSpec]) -> void:
	noise_texture = _make_noise(world_seed)
	terrain = ShaderMaterial.new()
	terrain.shader = load(TERRAIN_SHADER) as Shader
	terrain.set_shader_parameter("detail_noise", noise_texture)
	scorch = ShaderMaterial.new()
	scorch.shader = load(SCORCH_SHADER) as Shader
	scorch.set_shader_parameter("noise", noise_texture)
	rock_formation = ShaderMaterial.new()
	rock_formation.shader = load(ROCK_SHADER) as Shader
	rock_formation.set_shader_parameter("detail_noise", noise_texture)
	_flora_shader = load(FLORA_SHADER) as Shader
	for s: FloraSpec in specs:
		if s.kind == FloraSpec.Kind.PEBBLE:
			continue
		var m := ShaderMaterial.new()
		m.shader = _flora_shader
		m.set_shader_parameter("sway", s.sway)
		m.set_shader_parameter("glow_energy", FLORA_GLOW_ENERGY if s.glows else 0.0)
		m.set_shader_parameter("hue_variation", s.hue_variation)
		flora[s.id] = m
	stone = ShaderMaterial.new()
	stone.shader = _flora_shader
	stone.set_shader_parameter("sway", 0.0)
	stone.set_shader_parameter("hue_variation", 0.0)
	stone.set_shader_parameter("glow_floor", 0.35)
	stone.set_shader_parameter("roughness", 0.85)
	rock = _solid(Color.WHITE, 0.95, 0.0)
	hull = _solid(Color.WHITE, 0.45, 0.65)
	pod_shell = _solid(Color(0.92, 0.95, 1.0), 0.35, 0.3)
	dark_metal = _solid(Color(0.18, 0.18, 0.21), 0.6, 0.7)
	screen_glow = _emissive(Color(0.3, 1.0, 0.8), 2.0)
	warning_glow = _emissive(Color(1.0, 0.35, 0.1), 2.5)
	crystal = _emissive(Color(0.7, 0.35, 1.0), 2.2)


## Night-time bioluminescence 0..1 (flora + moss speckles + landmarks).
func set_night_glow(amount: float) -> void:
	_night_glow = amount
	for m: ShaderMaterial in flora.values():
		m.set_shader_parameter("glow", amount)
	for m: ShaderMaterial in _landmark.values():
		m.set_shader_parameter("glow", amount)
	for pair: Array in _glow_followers:
		(pair[0] as ShaderMaterial).set_shader_parameter(str(pair[1]), amount)
	stone.set_shader_parameter("glow", amount)
	terrain.set_shader_parameter("night_glow", amount)


## The trail wear texture (GroundWear levels, R8) the terrain shader samples; `corner` is the world x/z of
## its first texel's corner and `extent` the meters it spans.
func set_wear_map(tex: Texture2D, corner: Vector2, extent: float) -> void:
	terrain.set_shader_parameter("wear_map", tex)
	terrain.set_shader_parameter("wear_rect", Vector3(corner.x, corner.y, 1.0 / maxf(extent, 0.001)))


## Shared material of the landmark models (Blender vertex colours, flora shader without sway).
func landmark_material(glow_floor: float) -> ShaderMaterial:
	if _landmark.has(glow_floor):
		return _landmark[glow_floor]
	var m := ShaderMaterial.new()
	m.shader = _flora_shader
	m.set_shader_parameter("sway", 0.0)
	m.set_shader_parameter("hue_variation", 0.0)
	m.set_shader_parameter("glow_floor", glow_floor)
	m.set_shader_parameter("roughness", LANDMARK_ROUGHNESS)
	m.set_shader_parameter("glow", _night_glow)
	_landmark[glow_floor] = m
	if _heartbeat != null:
		follow_heartbeat(m, _heartbeat.landmark_gain)
	return m


## Wires the heartbeat into the shared materials (flora glow, terrain speckles, stones, landmarks).
func setup_heartbeat(cfg: HeartbeatConfig, origin: Vector3) -> void:
	_heartbeat = cfg
	_pulse_origin = origin
	for id: String in flora:
		follow_heartbeat(flora[id], cfg.flora_gain)
	follow_heartbeat(stone, cfg.landmark_gain)
	follow_heartbeat(terrain, cfg.terrain_gain)
	for m: ShaderMaterial in _landmark.values():
		follow_heartbeat(m, cfg.landmark_gain)


## Makes `material` (a shader with heartbeat.gdshaderinc) follow the heartbeat with this glow gain.
func follow_heartbeat(material: ShaderMaterial, gain: float) -> void:
	if _heartbeat == null or _pulse_mats.has(material):
		return
	material.set_shader_parameter("pulse_gain", gain)
	material.set_shader_parameter("pulse_origin", _pulse_origin)
	material.set_shader_parameter("pulse_speed", _heartbeat.wave_speed)
	material.set_shader_parameter("pulse_attack", _heartbeat.attack_s)
	material.set_shader_parameter("pulse_decay", _heartbeat.decay_s)
	material.set_shader_parameter("pulse_time", _pulse_time)
	_pulse_mats.append(material)


## Seconds since the current beat left the origin (IDLE_PULSE_TIME when no wave is out).
func set_pulse_time(t: float) -> void:
	_pulse_time = t
	for m: ShaderMaterial in _pulse_mats:
		m.set_shader_parameter("pulse_time", t)


## Makes `material`'s `param` follow the night glow from now on.
func follow_night_glow(material: ShaderMaterial, param: String) -> void:
	_glow_followers.append([material, param])
	material.set_shader_parameter(param, _night_glow)


func _solid(albedo: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = rough
	m.metallic = metal
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _emissive(color: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	return m


func _make_noise(world_seed: int) -> ImageTexture:
	var n := FastNoiseLite.new()
	n.seed = world_seed
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.fractal_octaves = 3
	n.frequency = NOISE_FREQUENCY
	var img := n.get_seamless_image(NOISE_SIZE, NOISE_SIZE)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
