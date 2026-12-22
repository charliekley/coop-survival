class_name EnvMaterials
extends RefCounted
## Builds the shared materials of one environment (client only; never created on headless runs).

## Tint and opacity of smoke and vapour at full night.
const NIGHT_SMOKE := Color(0.22, 0.24, 0.36, 0.6)
const TERRAIN_SHADER: String = "res://game/environment/shaders/terrain.gdshader"
## Emission strength of glowing flora (night bloom adds on top; higher reads as neon).
const FLORA_GLOW_ENERGY: float = 1.0
## How dark the grooves along UV.y lines get (gills, ribs, veins) and how blotchy the tissue is, on
## every Blender plant (flora.gdshader).
const PLANT_LINE_DEPTH: float = 0.36
const PLANT_MOTTLE: float = 0.3
## Share of sky-facing shading on plants (flora.gdshader soft_light).
const PLANT_SOFT_LIGHT: float = 0.45
const FLORA_SHADER: String = "res://game/environment/shaders/flora.gdshader"
const SCORCH_SHADER: String = "res://game/environment/shaders/scorch.gdshader"
const ROCK_SHADER: String = "res://game/environment/shaders/rock.gdshader"
const GRASS_SHADER: String = "res://game/environment/shaders/grass.gdshader"
## Terrain shader uniforms that ground.gdshaderinc shares (copied from terrain.gdshader's defaults so
## grass and plant bases take exactly the terrain's colours).
const GROUND_PARAMS: PackedStringArray = ["detail_scale", "macro_scale", "detail_strength", "macro_strength",
	"height_blend", "moss_color", "moss_dark", "moss_light", "soil_color", "grove_moss", "grove_dark",
	"badlands_ground", "badlands_dark", "badlands_pale", "barrens_ground", "barrens_dark"]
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
## Materials that include ground.gdshaderinc (flora, grass): they get the terrain maps (set_ground_maps).
var _ground_mats: Array[ShaderMaterial] = []
## Materials that include wind.gdshaderinc (flora, grass): they follow set_wind.
var _wind_mats: Array[ShaderMaterial] = []
var _wind: GrassConfig
var _wind_scale: float = 1.0
var _ground_maps: Dictionary = {}
## glow floor -> landmark ShaderMaterial (flora shader, rigid).
var _landmark: Dictionary = {}
## [ShaderMaterial, parameter name] pairs that follow the night glow (pool water, ...).
var _glow_followers: Array[Array] = []
var _night_glow: float = 0.0
var _night_dimmed: Array[StandardMaterial3D] = []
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
		m.set_shader_parameter("line_depth", PLANT_LINE_DEPTH if not s.mesh_path.is_empty() else 0.0)
		m.set_shader_parameter("mottle", PLANT_MOTTLE)
		m.set_shader_parameter("soft_light", PLANT_SOFT_LIGHT if s.sway > 0.0 else 0.0)
		m.set_shader_parameter("roughness", s.roughness)
		m.set_shader_parameter("base_blend", s.base_blend)
		m.set_shader_parameter("base_darken", s.base_darken)
		m.set_shader_parameter("base_height", s.base_height)
		_follow_ground(m)
		_follow_wind(m)
		flora[s.id] = m
	stone = ShaderMaterial.new()
	stone.shader = _flora_shader
	stone.set_shader_parameter("sway", 0.0)
	stone.set_shader_parameter("hue_variation", 0.0)
	stone.set_shader_parameter("glow_floor", 0.35)
	stone.set_shader_parameter("roughness", 0.85)
	rock = _solid(Color.WHITE, 0.95, 0.0)
	hull = _solid(Color.WHITE, 0.6, Livery.METAL.y)
	pod_shell = _solid(Livery.CERAMIC, Livery.PAINT.x, Livery.PAINT.y)
	dark_metal = _solid(Livery.DARK_METAL, Livery.METAL.x, Livery.METAL.y)
	screen_glow = _emissive(Livery.SCREEN, 1.0)
	warning_glow = _emissive(Color(1.0, 0.35, 0.1), 2.5)
	crystal = _emissive(Color(0.7, 0.35, 1.0), 2.2)


## Shared wind of flora and grass (GrassConfig "Wind"); storms scale it with set_wind_storm.
func setup_wind(cfg: GrassConfig) -> void:
	_wind = cfg
	for m: ShaderMaterial in _wind_mats:
		_apply_wind(m)


## 0 = calm weather .. 1 = full dust storm (wind_strength x GrassConfig.storm_wind).
func set_wind_storm(amount: float) -> void:
	if _wind == null:
		return
	var scale := lerpf(1.0, _wind.storm_wind, clampf(amount, 0.0, 1.0))
	if is_equal_approx(scale, _wind_scale):
		return
	_wind_scale = scale
	for m: ShaderMaterial in _wind_mats:
		m.set_shader_parameter("wind_strength", _wind.wind_strength * _wind_scale)


## The terrain height grid and grass mask (GrassField) for every ground-following material.
func set_ground_maps(heights: Texture2D, n: int, cell: float, mask: Texture2D, mask_n: int, mask_cell: float, half: float) -> void:
	_ground_maps = {"ground_height_map": heights, "ground_n": n, "ground_cell": cell, "ground_mask": mask,
		"mask_n": mask_n, "mask_cell": mask_cell, "ground_half": half}
	for m: ShaderMaterial in _ground_mats:
		for k: String in _ground_maps:
			m.set_shader_parameter(k, _ground_maps[k])


## A ground cover material (grass.gdshader) for `cfg`; follows the ground maps, wind, glow and heartbeat.
func grass_material(cfg: GrassConfig) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(GRASS_SHADER) as Shader
	for k: String in ["clump_spread", "root_sink", "fade_fraction", "far_widen", "root_darken", "root_fade",
			"tip_mix", "push_radius", "push_strength", "frill", "lean", "tip_glow", "height_min", "height_max", "slope_cut", "density_gain",
			"near_widen", "near_widen_radius", "near_fill", "near_fill_radius", "blade_specular"]:
		m.set_shader_parameter(k, cfg.get(k))
	m.set_shader_parameter("blade_width", cfg.width)
	m.set_shader_parameter("blade_wind", cfg.blade_wind)
	var tips := cfg.tip_colors
	for i in mini(tips.size(), BiomeMap.IDS.size()):
		m.set_shader_parameter("tip_" + BiomeMap.IDS[i], tips[i])
	_follow_ground(m)
	_follow_wind(m)
	follow_night_glow(m, "glow")
	if _heartbeat != null:
		follow_heartbeat(m, _heartbeat.flora_gain)
	return m


## Unshaded smoke and vapour take no light, so without this they stay daylight grey after dark.
func dim_at_night(m: StandardMaterial3D) -> void:
	_night_dimmed.append(m)
	_dim(m)


func _dim(m: StandardMaterial3D) -> void:
	m.albedo_color = Color.WHITE.lerp(NIGHT_SMOKE, _night_glow)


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
	for m: StandardMaterial3D in _night_dimmed:
		_dim(m)
	PropModel.set_night(amount)
	SalvageModel.set_night(amount)
	VehicleVisual.set_night(amount)


## The trail wear texture (GroundWear levels, R8) the terrain shader samples; `corner` is the world x/z of
## its first texel's corner and `extent` the meters it spans.
func set_wear_map(tex: Texture2D, corner: Vector2, extent: float) -> void:
	terrain.set_shader_parameter("wear_map", tex)
	terrain.set_shader_parameter("wear_rect", Vector3(corner.x, corner.y, 1.0 / maxf(extent, 0.001)))


## Scorched ground under the vent fields (VentFields.build_scorch_texture, R8 over the whole world);
## `corner` is the world x/z of its first texel's corner and `extent` the meters it spans.
func set_scorch_map(tex: Texture2D, corner: Vector2, extent: float, color: Color) -> void:
	terrain.set_shader_parameter("scorch_map", tex)
	terrain.set_shader_parameter("scorch_color", Color(color, 1.0))
	terrain.set_shader_parameter("scorch_rect", Vector3(corner.x, corner.y, 1.0 / maxf(extent, 0.001)))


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


func _follow_ground(m: ShaderMaterial) -> void:
	var terrain_shader := terrain.shader
	for k: String in GROUND_PARAMS:
		m.set_shader_parameter(k, RenderingServer.shader_get_parameter_default(terrain_shader.get_rid(), k))
	m.set_shader_parameter("detail_noise", noise_texture)
	for k: String in _ground_maps:
		m.set_shader_parameter(k, _ground_maps[k])
	_ground_mats.append(m)


func _follow_wind(m: ShaderMaterial) -> void:
	m.set_shader_parameter("wind_noise", noise_texture)
	_wind_mats.append(m)
	if _wind != null:
		_apply_wind(m)


func _apply_wind(m: ShaderMaterial) -> void:
	m.set_shader_parameter("wind_dir", _wind.wind_direction.normalized())
	m.set_shader_parameter("wind_strength", _wind.wind_strength * _wind_scale)
	m.set_shader_parameter("wind_gust_strength", _wind.wind_gust_strength)
	m.set_shader_parameter("wind_gust_frequency", _wind.wind_gust_frequency)
	m.set_shader_parameter("wind_gust_speed", _wind.wind_gust_speed)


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
