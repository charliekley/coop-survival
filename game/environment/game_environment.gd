class_name GameEnvironment
extends Node3D
## Terrain, sky, lighting, audio and points of interest for the world. Built deterministically from the
## world seed on every peer (visuals + collision are local; gameplay state is not stored here).
## OWNER: agent F (world/environment).
##
## CONTRACT (other systems rely on these):
##   build(seed, terrain_version)      - generate terrain/collision/POIs/rocks/flora. Called once by
##                                       World.configure(); terrain_version (world info "terrain_version")
##                                       keeps old saves on the terrain they were built on (TERRAIN_VERSION).
##   get_height(x, z) -> float         - terrain height (meters) at world x/z. Pure function of the seed and
##                                       terrain version; the single source of truth for terrain collision,
##                                       meshes and everything standing on the ground.
##   get_normal_y(x, z) -> float       - terrain surface normal Y (1 = flat), from get_height.
##   get_rock_zones() -> Array[Vector3] - (x, z, radius) of every solid rock formation (keep-outs for
##                                       resource nodes etc.).
##   get_spawn_point() -> Vector3      - default player spawn (inside the escape pod, by the hatch).
##   get_pod_transform() -> Transform3D - pod frame: origin = cabin floor centre, +Z out of the hatch,
##                                       +Y out of the floor (tilted on crash-crater terrain).
##   get_pod_crater(x, z) -> float     - how far the pod's crash crater / skid furrow moves the ground at
##                                       x/z (0 outside it; keep grass and build checks in mind).
##   get_poi(name) -> Vector3          - named points of interest: "crash_site", "pod", "cave",
##                                       "artifact", "ore_field", "grove", "aft_section", plus the landmarks
##                                       below. Unknown -> crash site.
##   get_poi_names() -> PackedStringArray
##   get_landmarks() -> PackedStringArray - exploration landmark POI ids placed in this world (subset of
##                                       config.landmarks: "monolith", "ruin_ring", "fossil", "geyser_field",
##                                       "glow_pool", "lost_pod"), e.g. for scan targets, logs and map markers.
##   get_landmark_spec(id) -> LandmarkSpec
##   set_time_of_day(t: float)         - 0..1 (0 = midnight, 0.5 = noon), driven by TimeService.
##   is_in_pod_air(pos) -> bool        - the crashed escape pod is a breathable safe zone.
##   is_in_wreck_air(pos) -> bool      - pod air or the aft section air pocket (the air provider).
##   get_world_size() -> float         - playable square side length in meters.
##   get_biome(x, z) -> int            - BiomeMap.Biome at x/z; get_biome_id() / get_biome_weights() too.
##   get_biome_blend(x, z) -> Vector4  - soft visual biome weights (wide noisy borders) for ground colour,
##                                       flora mix and ambience; get_biome_weights() stays the crisp one.
##   get_vent_sites() -> Array[Vector3] - thermal vents (badlands vent fields, seeded; on the ground).
##   get_vent_fields() -> Array[Vector3] - vent field centres.
##   is_near_vent(pos, radius) -> bool - within `radius` m (horizontally) of a vent (heat, geothermal taps).
##   get_wear(x, z) -> float           - 0..1 trail wear where players walk (GroundWear), on every peer.
##                                       Grass/flora thin out with it; signal `wear_changed(area)`.
##   get_decor_exclusions() -> Array[Vector3] - (x, z, radius) POI clearings kept free of flora / grass.
##   pulse_phase() -> float            - 0..1 position in the planet's heartbeat cycle at its origin
##                                       (0 = the beat). Signal `heartbeat(beat)` fires on every peer.
##   pulse_strength_at(pos) -> float   - 0..1 heartbeat wave strength passing `pos` right now.
##   get_world_clock() -> float        - world seconds (TimeService.get_world_seconds()) driving the beat.
## Collision (terrain, wreck, pod, cave, standing stones, boulders, rock formations, landmarks) is on
## physics layer 1, also headless.
## Everything visual (meshes, flora, sky shader work, audio) is skipped when the display server is headless.

signal built
## Night-time bioluminescence 0..1 changed (other systems' glowing models follow it).
signal night_glow_changed(amount: float)
## The planet's heartbeat: beat number `beat` just left the origin (every peer, also headless; derived
## from the replicated world clock, so host and clients beat together).
signal heartbeat(beat: int)
## A graphics preset was applied (clients only); other systems scale their own detail with it.
signal graphics_applied(data: GraphicsPresetData)
## Trail wear changed inside `area` (world x/z rect), on every peer (see get_wear).
signal wear_changed(area: Rect2)

## night_glow_changed fires when the glow moved at least this much (or reached 0 / 1).
## Samples of the day checked for distinct lighting (one per 10 in-game minutes).
const LIGHT_SCAN_STEPS := 144
const GLOW_SIGNAL_STEP: float = 0.01
## Ambient particle systems (smoke, geyser plumes) join this group; their amount follows the preset.
const PARTICLE_GROUP: StringName = &"env_particles"
## LandmarkSpec.max_surround_rise sampling: rings out to the radius, samples per ring.
const SURROUND_RINGS: int = 3
const SURROUND_SAMPLES: int = 12
## Terrain generator version of new worlds. 1 = gently rolling ground only (worlds saved before the
## landforms existed keep it, so their bases are not buried); 2 = hills, mesas, canyons, ridges,
## hummocks, outcrops and rock formations; 3 = the escape pod lies tilted in a crash crater at the end
## of a skid furrow; 4 = mesas have flat plateau tops with crisp rims and cliffs of even width (shaped
## by distance in from each tier's edge, _mesa_profile); 5 = the raised edge is the foot of a mountain range:
## scree, a rock face with buttresses and gullies, shoulders (_mountain_foot). Saved in the world info; bump it when generation
## changes in a way that would move the ground under existing saves.
const TERRAIN_VERSION: int = 5
const LEGACY_TERRAIN_VERSION: int = 1
## First versions with the landforms / with the pod's crash crater.
const LANDFORMS_TERRAIN_VERSION: int = 2
const POD_CRATER_TERRAIN_VERSION: int = 3
## First version with flat-topped, distance-shaped mesas.
const PLATEAU_TERRAIN_VERSION: int = 4
## First version whose raised edge is shaped as the foot of the mountains.
const MOUNTAIN_FOOT_TERRAIN_VERSION: int = 5

@export var config: EnvironmentConfig
@export var sky_config: SkyConfig
@export var heartbeat_config: HeartbeatConfig
@export var grass_config: GrassConfig
@export var vent_config: VentConfig

var world_seed: int = 0
var terrain_version: int = TERRAIN_VERSION
var time_of_day: float = 0.3
var world_size: float:
	get:
		return config.world_size if config != null else 0.0

var _noise: FastNoiseLite
var _detail: FastNoiseLite
var _rim: FastNoiseLite
var _hills: FastNoiseLite
var _ridge: FastNoiseLite
var _mesa: FastNoiseLite
var _mesa_ramp: FastNoiseLite
var _canyon: FastNoiseLite
var _canyon_gate: FastNoiseLite
var _hummock: FastNoiseLite
var _jag: FastNoiseLite
var _jag_patch: FastNoiseLite
var _spur: FastNoiseLite
var _spur_bend: FastNoiseLite
var _swell: FastNoiseLite
var _rubble: FastNoiseLite
## Landforms on (terrain version >= 2).
var _features: bool = true
## Pod crash crater on (terrain version >= 3): centre (x, z), the pod frame's +X (furrow) and +Z (hatch)
## directions on the ground.
var _crater: bool = true
## Distance-shaped plateau mesas on (terrain version >= 4).
var _plateaus: bool = true
## Edge shaped as the foot of the mountains (terrain version >= 5).
var _foothills: bool = true
var _crater_centre: Vector2 = Vector2.ZERO
var _crater_x: Vector2 = Vector2.RIGHT
var _crater_z: Vector2 = Vector2.DOWN
## Areas (x, z, radius) where the landforms fade out: POI pads and clearings.
var _calm: Array[Vector3] = []
## Biome weights cached for the landforms (row-major grid, 4 floats per node).
var _feature_biomes := PackedVector4Array()
var _feature_biome_n: int = 0
var _rocks: RockScatter
var _vents: VentFields = VentFields.new()
var _pois: Dictionary = {}
## Current dust storm amount (0..1), for effects and tests.
var storm_amount: float = 0.0
var _pads: Array[Vector4] = []
## Most height samples are far from any POI. Only test overlapping circles, preserving
## their original order. Until placement is finished use the full mutable arrays.
const ZONE_CELL := 48.0
var _zone_indexed := false
var _pad_bins: Dictionary = {}
var _path_bins: Dictionary = {}
var _calm_bins: Dictionary = {}
var _no_zones: Array = []
var _pad_heights: PackedFloat32Array = PackedFloat32Array()
var _paths: Array[Vector4] = []
var _exclusions: Array[Vector3] = []
var _built: bool = false
var _generated: Node3D
var _mats: EnvMaterials
var _terrain: TerrainBuilder
var _flora: FloraScatter
var _grass: GrassField
var _sky: SkyDirector
var _dust: StormDust
var _weather_view: WeatherView
var _particle_density: float = 1.0
var _dust_fraction: float = 0.0
var _audio: AudioDirector
var _music: MusicDirector
var _governor: FrameGovernor
var _previewing: bool = false
var _heartbeat_fx: HeartbeatFx
var _biomes: BiomeMap = BiomeMap.new()
var _wear: GroundWear
var _last_glow: float = -1.0
var _landmarks: PackedStringArray = PackedStringArray()
## Current graphics preset (null until one is applied; never on headless runs).
var graphics: GraphicsPresetData
var _clock: float = 0.0
var _clock_set: bool = false
## No beat, glow wave or hum any more: the story turned the pumps off (AftermathService sets it on every peer).
var heart_silent: bool = false
var _last_beat: int = 0
var _pulse_origin: Vector3 = Vector3.ZERO
var _pulse_window: float = 0.0
var _pulse_idle: bool = true
## Landmark lights that swell with the heartbeat: [OmniLight3D, base energy].
var _pulse_lights: Array[Array] = []

@onready var sun: DirectionalLight3D = $Sun
@onready var moon: DirectionalLight3D = $Moon
@onready var world_env: WorldEnvironment = $WorldEnvironment


func _ready() -> void:
	_ensure_config()
	_sky = SkyDirector.new()
	_sky.name = "SkyDirector"
	add_child(_sky)
	_sky.setup(sky_config, sun, moon, world_env)
	_sky.single_light = RenderingServer.get_current_rendering_method() == CrashGuard.COMPATIBILITY_METHOD
	if not Settings.changed.is_connected(_on_setting_changed):
		Settings.changed.connect(_on_setting_changed)


func _exit_tree() -> void:
	if Settings.changed.is_connected(_on_setting_changed):
		Settings.changed.disconnect(_on_setting_changed)


func _ensure_config() -> void:
	if config == null:
		config = load("res://game/environment/environment_config.tres") as EnvironmentConfig
	if sky_config == null:
		sky_config = load("res://game/environment/sky_config.tres") as SkyConfig
	if heartbeat_config == null:
		heartbeat_config = load("res://game/environment/heartbeat_config.tres") as HeartbeatConfig
	if grass_config == null:
		grass_config = load("res://game/environment/grass_config.tres") as GrassConfig
	if vent_config == null:
		vent_config = load("res://game/environment/vent_config.tres") as VentConfig


func report_loading(progress: float) -> void:
	if is_inside_tree() and get_tree().has_group(&"world_descent"):
		get_tree().call_group(&"world_descent", &"advance", progress)


func build(p_seed: int, p_terrain_version: int = TERRAIN_VERSION) -> void:
	_ensure_config()
	world_seed = p_seed
	terrain_version = p_terrain_version
	_features = terrain_version >= LANDFORMS_TERRAIN_VERSION
	_crater = terrain_version >= POD_CRATER_TERRAIN_VERSION
	_plateaus = terrain_version >= PLATEAU_TERRAIN_VERSION
	_foothills = terrain_version >= MOUNTAIN_FOOT_TERRAIN_VERSION
	_clear_generated()
	report_loading(0.1)
	_setup_noise()
	_zone_indexed = false
	_place_pois()
	# After the biome map (landmarks seek their biome) and from their own RNG, so the original POIs,
	# biomes and resource nodes of older worlds stay where they were.
	_place_landmarks()
	_index_zones()
	# Vent fields: own RNG, after the landmarks (they keep clear of them); their scorched ground keeps
	# flora, grass and rocks out but never changes the terrain height.
	_vents.place(self, vent_config, world_seed)
	for f: Vector3 in _vents.fields:
		_exclusions.append(Vector3(f.x, f.z, vent_config.decor_clear_radius))
	_setup_heartbeat()
	_generated = Node3D.new()
	_generated.name = "Generated"
	add_child(_generated)
	var visual := not _is_headless()
	_mats = EnvMaterials.new(p_seed, config.flora) if visual else null
	if visual:
		_mats.setup_heartbeat(heartbeat_config, _pulse_origin)
		_mats.setup_wind(grass_config)
	_terrain = TerrainBuilder.new()
	_terrain.build(self, _generated, _mats.terrain if visual else null)
	if visual:
		var mountains := MountainRange.new()
		_generated.add_child(mountains)
		mountains.build(self, _terrain.drawn, _mats.noise_texture)
	report_loading(0.51)
	PoiBuilder.new().build(self, _generated, _mats)
	var landmarks := LandmarkBuilder.new()
	landmarks.build(self, _generated, _mats)
	report_loading(0.58)
	_rocks = RockScatter.new()
	if _features:
		_rocks.build(self, _generated, _mats, _terrain.heights)
	if visual:
		_vents.build_visuals(self, _generated)
		_mats.set_scorch_map(_vents.build_scorch_texture(self), _vents.scorch_corner(self), get_world_size(),
				vent_config.scorch_color)
	_pulse_lights.clear()
	for l: OmniLight3D in landmarks.lights:
		_pulse_lights.append([l, l.light_energy])
	if visual:
		_flora = FloraScatter.new()
		_flora.build(self, _generated, _mats)
		report_loading(0.79)
		_grass = GrassField.new()
		_grass.setup(self, _terrain.heights, _mats, grass_config, _flora.base_points)
		_generated.add_child(_grass)
		if _audio == null:
			_audio = AudioDirector.new()
			_audio.name = "AudioDirector"
			add_child(_audio)
		_audio.setup_world(self)
		if _music == null:
			_music = MusicDirector.new()
			_music.name = "MusicDirector"
			add_child(_music)
		_music.setup(self)
		if _heartbeat_fx == null:
			_heartbeat_fx = HeartbeatFx.new()
			_heartbeat_fx.name = "HeartbeatFx"
			add_child(_heartbeat_fx)
		_heartbeat_fx.setup(self, heartbeat_config)
		var drift := AmbientDrift.new()
		_generated.add_child(drift)
		drift.setup(self)
		_weather_view = WeatherView.new()
		_weather_view.name = "WeatherView"
		_generated.add_child(_weather_view)
		_weather_view.setup(self, _sky, _mats, drift, _audio)
		var verge := preload("res://game/environment/verge.gd").new()
		_generated.add_child(verge)
		verge.setup(self)
		if _governor == null and not _is_headless():
			_governor = FrameGovernor.new()
			_governor.name = "FrameGovernor"
			add_child(_governor)
			_governor.scale_changed.connect(func(_f: float) -> void: _apply_render_scale())
		apply_graphics_preset(str(Settings.get_value("graphics_preset", GraphicsPresets.DEFAULT_PRESET)))
	report_loading(0.87)
	_built = true
	set_time_of_day(time_of_day)
	built.emit()


# --- Queries (contract) ---------------------------------------------------------------------------

func get_height(x: float, z: float) -> float:
	if _noise == null:
		return 0.0
	var h := _raw_height(x, z)
	var out := _beyond(x, z) if _foothills else 0.0
	if _features and out < config.foot_landform_fade:
		h += _landforms(x, z) * (1.0 - smoothstep(0.0, config.foot_landform_fade, out))
	var indices: Array = _pad_bins.get(_zone_cell(x, z), _no_zones) if _zone_indexed else range(_pads.size())
	for i: int in indices:
		var pad := _pads[i]
		var d := Vector2(x - pad.x, z - pad.y).length()
		var w := 1.0 - smoothstep(pad.z, pad.z + pad.w, d)
		if w > 0.0:
			h = lerpf(h, _pad_heights[i], w)
	if _crater:
		h += _pod_crater(x, z)
	if _foothills:
		return h + _mountain_foot(x, z, out) if out > 0.0 else h
	var edge := maxf(absf(x), absf(z)) - (config.world_size * 0.5 - config.rim_margin)
	if edge > 0.0:
		# Craggy ridges instead of a smooth bowl wall (ridged noise scales the rise).
		h += edge * edge * config.rim_strength * (1.0 + _rim.get_noise_2d(x, z) * config.rim_crag)
	return h


## Read-only terrain samples for local displays. Same grid as the collision surface.
func get_height_grid() -> PackedFloat32Array:
	return _terrain.heights if _terrain != null else PackedFloat32Array()


## Inside the escape pod, on the cabin floor just in from the centre toward the hatch.
func get_spawn_point() -> Vector3:
	return get_pod_transform() * Vector3(0.0, config.pod_spawn_lift, config.pod_spawn_inset)


## The escape pod's frame: origin at the centre of the cabin floor, +Z out through the hatch (which
## faces the crash site), +Y up out of the floor. Fixtures inside the pod are placed in this frame. On
## crash-crater terrain (version 3+) the pod lies rolled onto its -X side by config.pod_tilt_deg.
func get_pod_transform() -> Transform3D:
	var pod: Vector3 = _pois.get("pod", Vector3.ZERO)
	var crash: Vector3 = _pois.get("crash_site", Vector3.ZERO)
	var yaw := atan2(crash.x - pod.x, crash.z - pod.z)
	var basis := Basis(Vector3.UP, yaw)
	if _crater:
		basis = basis * Basis(Vector3.BACK, deg_to_rad(config.pod_tilt_deg))
	return Transform3D(basis, pod + Vector3.UP * config.pod_floor_height)


func get_poi(poi_name: String) -> Vector3:
	return _pois.get(poi_name, _pois.get("crash_site", Vector3.ZERO))


func get_poi_names() -> PackedStringArray:
	return PackedStringArray(_pois.keys())


## Landmark POI ids placed in this world, in config order.
func get_landmarks() -> PackedStringArray:
	return _landmarks.duplicate()


func get_landmark_spec(id: String) -> LandmarkSpec:
	for spec: LandmarkSpec in config.landmarks:
		if spec.id == id:
			return spec
	return null


## Whether this world's raised edge is shaped as the foot of the mountains (terrain version 5+).
func has_mountain_foot() -> bool:
	return _foothills


func get_world_size() -> float:
	return config.world_size


## Dominant biome at x/z (BiomeMap.Biome).
func get_biome(x: float, z: float) -> int:
	return _biomes.biome_at(x, z)


## Biome id ("meadow", "grove", "badlands", "barrens") at x/z, as used by data.
func get_biome_id(x: float, z: float) -> String:
	return _biomes.id_at(x, z)


## Blend weights (meadow, grove, badlands, barrens) at x/z: the gameplay biomes (crisp borders; their
## argmax is get_biome). Landforms, resource placement and landmark placement use these.
func get_biome_weights(x: float, z: float) -> Vector4:
	return _biomes.weights(x, z)


## Soft visual biome weights at x/z: the same biomes with wide, noisy transition bands (ground colour,
## flora mix, ambience). Same dominant biome as get_biome_weights away from the borders.
func get_biome_blend(x: float, z: float) -> Vector4:
	return _biomes.blend_weights(x, z)


## 0..1 trail wear at x/z: ground worn by players walking over it (GroundWear, replicated to every peer).
## Grass and flora should thin out with it.
func get_wear(x: float, z: float) -> float:
	return _wear.get_wear(x, z) if _wear != null else 0.0


## Called by GroundWear.setup on every peer.
func attach_wear(wear: GroundWear) -> void:
	if _wear != null and _wear.wear_changed.is_connected(_on_wear_changed):
		_wear.wear_changed.disconnect(_on_wear_changed)
	_wear = wear
	_wear.wear_changed.connect(_on_wear_changed)


## The wear texture the terrain shader samples (clients with visuals). `extent` = world meters it spans.
func set_wear_texture(tex: Texture2D, corner: Vector2, extent: float) -> void:
	if _mats != null:
		_mats.set_wear_map(tex, corner, extent)


func _on_wear_changed(area: Rect2) -> void:
	wear_changed.emit(area)


## Height offset of the pod's crash crater and skid furrow at x/z (0 outside it or on older terrain).
func get_pod_crater(x: float, z: float) -> float:
	return _pod_crater(x, z) if _crater and _noise != null else 0.0


func is_in_pod_air(pos: Vector3) -> bool:
	return pos.distance_to(get_poi("pod")) < config.pod_air_radius


## Inside the pod's cabin (a World shelter provider, registered by SurvivalService): night predators stay
## out and won't attack, storms can't reach you. The ramp outside doesn't count.
func is_in_pod_cabin(pos: Vector3) -> bool:
	if not _pois.has("pod"):
		return false
	var at := get_pod_transform().affine_inverse() * pos
	return Vector2(at.x, at.z).length() <= config.pod_inner_radius \
		and at.y >= config.pod_shelter_height.x and at.y <= config.pod_shelter_height.y


## Pod air or the aft section's air pocket (registered as an air provider by SurvivalService).
func is_in_wreck_air(pos: Vector3) -> bool:
	if is_in_pod_air(pos):
		return true
	if not _pois.has("aft_section"):
		return false
	return pos.distance_to(get_poi("aft_section") + config.aft_air_offset) < config.aft_air_radius


## 1 on a route between the crash site and the other POIs, fading to 0 within a few meters. Routes are
## not drawn (no visible path; trails come from players walking, see get_wear): they only keep the
## ground gentle (no landforms) and solid rocks off, and thin the flora slightly.
func get_path_mask(x: float, z: float) -> float:
	return 1.0 - smoothstep(config.path_width * 0.3, config.path_width * 0.6, _path_distance(x, z))


## Route segments (x0, z0, x1, z1) from the crash site to each POI.
func get_path_segments() -> Array[Vector4]:
	return _paths.duplicate()


## True when decorations (flora, boulders) may be placed at x/z with the given extra clearance.
## `soft_routes`: small decor (flora, pebbles) is only thinned on the routes (keeps `route_flora_keep` of
## it, by a stable hash of the spot), so they leave no bare stripe; solid things keep off entirely.
func is_clear_for_decor(x: float, z: float, margin: float = 0.0, soft_routes: bool = false) -> bool:
	for ex in _exclusions:
		if Vector2(x - ex.x, z - ex.y).length() < ex.z + margin:
			return false
	var keep_out := config.path_width * 0.5 + margin
	var d := _path_distance(x, z)
	if d >= keep_out:
		return true
	if not soft_routes:
		return false
	var keep := lerpf(config.route_flora_keep, 1.0, d / keep_out)
	return _spot_hash(x, z) < keep


## Stable 0..1 hash of a spot (same on every peer).
static func _spot_hash(x: float, z: float) -> float:
	return float(hash(Vector2i(roundi(x * 16.0), roundi(z * 16.0))) & 0xffff) / 65535.0


## Decor exclusion circles (x, z, radius): POI clearings where no flora grows (crash site first).
func get_decor_exclusions() -> Array[Vector3]:
	return _exclusions.duplicate()


## (x, z, radius) of every larger plant's foot (empty in sessions without visuals, which grow no flora).
func get_flora_bases() -> PackedVector3Array:
	return _flora.base_points if _flora != null else PackedVector3Array()


## The ground cover around the camera (null on headless runs and before build()).
func get_grass() -> GrassField:
	return _grass


## The shared material of a flora kind (FloraSpec id); null on headless runs or for an unknown id. The
## spire mantis disguises itself with the rock spire's, so it matches the real ones exactly.
func get_flora_material(id: String) -> Material:
	return _mats.flora.get(id) as Material if _mats != null else null


func _path_distance(x: float, z: float) -> float:
	return _segment_distance(x, z, _paths)


func _segment_distance(x: float, z: float, segments: Array) -> float:
	var best := INF
	var p := Vector2(x, z)
	for seg: Vector4 in segments:
		var a := Vector2(seg.x, seg.y)
		var ab := Vector2(seg.z, seg.w) - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * t))
	return best


## Thermal vents (on the ground), deterministic from the seed; empty before build().
func get_vent_sites() -> Array[Vector3]:
	return _vents.sites.duplicate()


## Vent field centres (on the ground).
func get_vent_fields() -> Array[Vector3]:
	return _vents.fields.duplicate()


## True when `pos` is within `radius` meters (horizontally) of a thermal vent.
func is_near_vent(pos: Vector3, radius: float) -> bool:
	return _vents.is_near(pos, radius)


## (x, z, radius) of every solid rock formation (empty on legacy terrain and before build()).
func get_rock_zones() -> Array[Vector3]:
	if _rocks == null:
		return [] as Array[Vector3]
	return _rocks.zones.duplicate()


## Rock formation instance counts per RockSpec id (for tests and budgets).
func get_rock_counts() -> Dictionary:
	return _rocks.counts.duplicate() if _rocks != null else {}


## Surface normal Y (1 = flat), by finite differences.
func get_normal_y(x: float, z: float) -> float:
	var e := 1.0
	var dx := get_height(x - e, z) - get_height(x + e, z)
	var dz := get_height(x, z - e) - get_height(x, z + e)
	return Vector3(dx, 2.0 * e, dz).normalized().y


## Unit vectors pointing at the sun / main moon (for effects, tests and tools).
func get_sun_direction() -> Vector3:
	return _sky.sun_vector if _sky != null else Vector3.UP


func get_moon_direction() -> Vector3:
	return _sky.moon_vector if _sky != null else Vector3.DOWN


## Current night-time bioluminescence 0..1 (0 by day).
func get_night_glow() -> float:
	return _sky.night_amount * sky_config.night_glow_strength if _sky != null and sky_config != null else 0.0


# --- Heartbeat ------------------------------------------------------------------------------------

## World seconds driving the heartbeat (set every frame by TimeService from the replicated clock).
func get_world_clock() -> float:
	return _clock


## 0..1 position in the heartbeat cycle at its origin (0 = the beat leaves the origin).
func pulse_phase() -> float:
	return Heartbeat.phase(_clock, heartbeat_config.period_s) if heartbeat_config != null else 0.0


## Seconds between beats.
func pulse_period() -> float:
	return heartbeat_config.period_s if heartbeat_config != null else 0.0


## Where every beat starts (the monolith, else the crash site).
func get_heartbeat_origin() -> Vector3:
	return _pulse_origin


## 0..1 strength of the heartbeat wave passing `pos` now (it reaches far places later).
func pulse_strength_at(pos: Vector3) -> float:
	if heartbeat_config == null or heart_silent:
		return 0.0
	var d := Vector2(pos.x - _pulse_origin.x, pos.z - _pulse_origin.z).length()
	return Heartbeat.strength(_clock, d, heartbeat_config)


## Advances the world clock (TimeService does this every frame on every peer). Emits `heartbeat` when
## a beat boundary is crossed (once, even after a long jump such as sleeping through the night).
func set_world_clock(seconds: float) -> void:
	_ensure_config()
	var period := heartbeat_config.period_s
	var beat := Heartbeat.beat_index(seconds, period)
	var first := not _clock_set
	_clock = seconds
	_clock_set = true
	if first or beat < _last_beat - 1:
		# First clock, or a real rewind (debug time jump): resynchronise silently.
		_last_beat = beat
	elif beat > _last_beat:
		# A client's clock may jitter back a little on a sync; it never re-fires the same beat.
		_last_beat = beat
		if not heart_silent:
			heartbeat.emit(beat)
	_update_pulse_visuals()


func _setup_heartbeat() -> void:
	_pulse_origin = _pois.get(heartbeat_config.origin_poi, _pois.get("crash_site", Vector3.ZERO))
	# The wave must be able to reach the far corner of the map before it is declared idle.
	var corner := Vector2(absf(_pulse_origin.x), absf(_pulse_origin.z)) + Vector2.ONE * config.world_size * 0.5
	_pulse_window = heartbeat_config.active_window(corner.length())
	_pulse_idle = true


func _update_pulse_visuals() -> void:
	if _mats == null:
		return
	var since := Heartbeat.since_beat(_clock, heartbeat_config.period_s)
	if since < _pulse_window and not heart_silent:
		_pulse_idle = false
		_mats.set_pulse_time(since)
		for pair: Array in _pulse_lights:
			var l := pair[0] as OmniLight3D
			if is_instance_valid(l):
				l.light_energy = float(pair[1]) * (1.0 + heartbeat_config.light_gain * pulse_strength_at(l.global_position))
	elif not _pulse_idle:
		_pulse_idle = true
		_mats.set_pulse_time(EnvMaterials.IDLE_PULSE_TIME)
		for pair: Array in _pulse_lights:
			if is_instance_valid(pair[0]):
				(pair[0] as OmniLight3D).light_energy = float(pair[1])


## Makes a material with the heartbeat uniforms (heartbeat.gdshaderinc) pulse too, e.g. resource node
## models. No-op on headless runs.
func follow_heartbeat(material: ShaderMaterial, gain: float) -> void:
	if _mats != null and material != null:
		_mats.follow_heartbeat(material, gain)


# --- Time of day / settings -----------------------------------------------------------------------

func set_time_of_day(t: float) -> void:
	time_of_day = fposmod(t, 1.0)
	if _sky == null or _previewing:
		return
	_sky.apply(time_of_day, not _built)
	_apply_night_glow()
	if _audio != null:
		_audio.set_night(_sky.night_amount > 0.5)
		_audio.set_night_amount(_sky.night_amount)


func _apply_night_glow() -> void:
	var glow := get_night_glow()
	if _mats != null:
		_mats.set_night_glow(glow)
		StructurePiece.glass_material().emission_energy_multiplier = .22 * glow
	if absf(glow - _last_glow) >= GLOW_SIGNAL_STEP or (glow != _last_glow and (glow == 0.0 or glow == 1.0)):
		_last_glow = glow
		night_glow_changed.emit(glow)


## Shows the light of another hour without touching the clock or the sounds (ShaderWarmup).
func preview_time(t: float) -> void:
	if _sky == null:
		return
	_previewing = true
	_sky.apply(fposmod(t, 1.0), true)
	_apply_night_glow()


## One hour for every combination of sun and moon the day goes through, darkest first.
func distinct_light_hours() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if _sky == null:
		return out
	var seen := {}
	for i in LIGHT_SCAN_STEPS:
		var t := float(i) / LIGHT_SCAN_STEPS
		var key := _sky.lighting_key(t)
		if not seen.has(key):
			seen[key] = true
			out.append(t)
	_sky.apply(time_of_day, true)
	return out


func end_preview() -> void:
	_previewing = false
	if _sky != null:
		_sky.apply(time_of_day, true)
	set_time_of_day(time_of_day)


## Dust storm look: 0 = clear .. 1 = full storm (thicker, dust-tinted fog). Cheap when unchanged.
func set_storm(amount: float, color: Color, fog_density: float) -> void:
	storm_amount = amount
	if _weather_view == null:
		return
	# WeatherView eases the look toward the storm and blends it with the local weather.
	_weather_view.set_storm(amount, color, fog_density)


## The camera is under a roof: dust blows past outside but not through the room.
func set_dust_indoors(indoors: bool) -> void:
	if _dust != null and _dust.indoors != indoors:
		_dust.indoors = indoors


## Share (0..1) of the storm dust to draw (WeatherView: planet-wide storms and badlands gales).
func set_dust(fraction: float) -> void:
	if _dust == null and fraction > 0.0:
		_dust = StormDust.new()
		add_child(_dust)
	_dust_fraction = fraction
	if _dust != null:
		_dust.set_amount_fraction(fraction * _particle_density)


## Linear colour of the sky low over the horizon in direction `dir`, weather haze included.
func get_horizon_color(dir: Vector3) -> Vector3:
	return _sky.horizon_color(dir) if _sky != null else Vector3.ZERO


## The local adaptive score (null on headless runs).
func get_music() -> MusicDirector:
	return _music


## 0..1 share of ambient particles the graphics preset draws.
func get_particle_density() -> float:
	return clampf(_particle_density, 0.0, 1.0)


## Meters inside the crystal cave's ring (negative outside).
func cave_depth(x: float, z: float) -> float:
	var c := get_poi("cave")
	return config.cave_ring_radius - Vector2(x - c.x, z - c.z).length()


## Applies "low" | "medium" | "high" to the viewport, environment, shadows, flora and terrain LOD.
func apply_graphics_preset(preset: String) -> void:
	if world_env == null or _is_headless():
		return
	var data := GraphicsPresets.apply(get_viewport(), world_env.environment, preset, _render_scale_setting())
	graphics = data
	_apply_render_scale()
	if _sky != null:
		_sky.set_moon_shadows(data.moon_shadows)
		_sky.set_shadow_distance(data.shadow_max_distance)
		_sky.set_shadow_splits(data.shadow_splits)
		_sky.set_sky_quality(data.sky_twinkle, data.sky_radiance_size, data.sky_update_step)
		if _mats != null:
			_sky.set_cloud_map(_mats.noise_texture, data.terrain_detail)
	if _flora != null:
		_flora.set_quality(data.flora_density, data.flora_visibility, data.flora_shadows, data.flora_fade)
	if _grass != null:
		_grass.set_quality(data.grass_density, data.grass_radius, data.grass_shadows)
	if _rocks != null:
		_rocks.set_quality(data.rock_detail_density, data.flora_visibility, data.rock_shadows, data.flora_fade)
	if _terrain != null:
		_terrain.set_lod_distance(data.terrain_lod_distance)
	if _mats != null:
		_mats.terrain.set_shader_parameter("high_detail", data.terrain_detail)
	_particle_density = data.particle_density
	for p: Node in get_tree().get_nodes_in_group(PARTICLE_GROUP):
		if is_ancestor_of(p):
			(p as GPUParticles3D).amount_ratio = _particle_density
	if _dust != null:
		_dust.set_amount_fraction(_dust_fraction * _particle_density)
	if _heartbeat_fx != null:
		_heartbeat_fx.set_particle_density(_particle_density)
	graphics_applied.emit(data)


func _on_setting_changed(key: String, value: Variant) -> void:
	if key == "graphics_preset":
		apply_graphics_preset(str(value))
	elif key == "safe_graphics":
		apply_graphics_preset(str(Settings.get_value("graphics_preset", GraphicsPresets.DEFAULT_PRESET)))
	elif key == "render_scale":
		_apply_render_scale(float(value))


## The chosen 3D resolution, lowered while the frame governor finds the GPU overloaded.
func _apply_render_scale(setting: float = _render_scale_setting()) -> void:
	if graphics == null:
		return
	var scale := GraphicsPresets.resolve_render_scale(graphics, setting)
	if _governor != null:
		scale *= _governor.factor()
	GraphicsPresets.apply_render_scale(get_viewport(), graphics, scale)


## The player's render scale override (GraphicsPresets.RENDER_SCALE_AUTO = follow the preset).
func _render_scale_setting() -> float:
	return float(Settings.get_value("render_scale", GraphicsPresets.RENDER_SCALE_AUTO))


# --- Generation -----------------------------------------------------------------------------------

## True when no visuals should be built: a headless run, or a session that opted out (tests).
func _is_headless() -> bool:
	var w := World.of(self)
	return not w.wants_visuals() if w != null else DisplayServer.get_name() == "headless"


func _clear_generated() -> void:
	if _generated != null and is_instance_valid(_generated):
		remove_child(_generated)
		_generated.queue_free()
	_generated = null
	_flora = null
	_grass = null
	_weather_view = null
	_terrain = null
	_rocks = null


func _setup_noise() -> void:
	_noise = FastNoiseLite.new()
	_noise.seed = world_seed
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = config.height_frequency
	_noise.fractal_octaves = config.height_octaves
	_detail = FastNoiseLite.new()
	_detail.seed = world_seed + 7
	_detail.frequency = config.detail_frequency
	_rim = FastNoiseLite.new()
	_rim.seed = world_seed + 13
	_rim.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_rim.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_rim.fractal_octaves = 3
	_rim.frequency = config.rim_crag_frequency
	_hills = _make_noise(21, config.hill_frequency, FastNoiseLite.FRACTAL_FBM, 3)
	_ridge = _make_noise(22, config.ridge_frequency, FastNoiseLite.FRACTAL_NONE, 1)
	_mesa = _make_noise(23, config.mesa_frequency, FastNoiseLite.FRACTAL_FBM, 2)
	_mesa_ramp = _make_noise(24, config.mesa_ramp_frequency, FastNoiseLite.FRACTAL_NONE, 1)
	_canyon = _make_noise(25, config.canyon_frequency, FastNoiseLite.FRACTAL_FBM, 2)
	_canyon_gate = _make_noise(26, config.canyon_gate_frequency, FastNoiseLite.FRACTAL_NONE, 1)
	_hummock = _make_noise(27, config.hummock_frequency, FastNoiseLite.FRACTAL_NONE, 1)
	_jag = _make_noise(28, config.jag_frequency, FastNoiseLite.FRACTAL_FBM, 2)
	_jag_patch = _make_noise(29, config.jag_patch_frequency, FastNoiseLite.FRACTAL_NONE, 1)
	_spur = _make_noise(31, config.foot_spur_frequency, FastNoiseLite.FRACTAL_FBM, 2)
	_spur_bend = _make_noise(32, config.foot_spur_frequency * 1.5, FastNoiseLite.FRACTAL_NONE, 1)
	_swell = _make_noise(33, config.foot_swell_frequency, FastNoiseLite.FRACTAL_FBM, 2)
	_rubble = _make_noise(34, config.foot_rubble_frequency, FastNoiseLite.FRACTAL_FBM, 2)


func _make_noise(salt: int, frequency: float, fractal: FastNoiseLite.FractalType, octaves: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = world_seed + salt
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = frequency
	n.fractal_type = fractal
	n.fractal_octaves = octaves
	return n


func _raw_height(x: float, z: float) -> float:
	return _noise.get_noise_2d(x, z) * config.height_scale + _detail.get_noise_2d(x, z) * config.detail_amplitude


## The landforms on top of the base noise: per-biome hills, ridges, terraced mesas, canyons, hummocks and
## jagged outcrops, faded out around POIs and footpaths (so those stay flat and walkable).
func _landforms(x: float, z: float) -> float:
	var calm := _calm_factor(x, z)
	if calm <= 0.0:
		return 0.0
	var c := config
	var w := _feature_weights(x, z)
	var h := 0.0
	var amp := w.dot(c.hill_amplitude)
	if amp > 0.0:
		h += _hills.get_noise_2d(x, z) * amp
	amp = w.dot(c.ridge_amplitude)
	if amp > 0.0:
		var r := 1.0 - absf(_ridge.get_noise_2d(x, z))
		h += r * r * amp
	amp = w.dot(c.mesa_height)
	if amp > 0.0 and _plateaus:
		var m := _mesa.get_noise_2d(x, z)
		if m > c.mesa_threshold:
			var top := _mesa_profile(x, z, m)
			# Plateau tops lose most of the rolling hills under them: flat, not domed.
			h = h * (1.0 - top * c.mesa_top_calm) + top * amp
	elif amp > 0.0:
		var m := _mesa.get_noise_2d(x, z)
		if m > c.mesa_threshold:
			# Ramp noise squared: most edges are sheer, a few are long walkable slopes up.
			var ramp := 0.5 + 0.5 * _mesa_ramp.get_noise_2d(x, z)
			ramp *= ramp
			var v := smoothstep(c.mesa_threshold, c.mesa_threshold + lerpf(c.mesa_edge.x, c.mesa_edge.y, ramp), m)
			h += _terrace(v * c.mesa_tiers, lerpf(c.mesa_step_softness.x, c.mesa_step_softness.y, ramp)) / c.mesa_tiers * amp
	amp = w.dot(c.canyon_depth)
	if amp > 0.0:
		var gate := smoothstep(c.canyon_gate.x, c.canyon_gate.y, _canyon_gate.get_noise_2d(x, z))
		if gate > 0.0:
			var cut := 1.0 - smoothstep(c.canyon_width.x, c.canyon_width.y, absf(_canyon.get_noise_2d(x, z)))
			h -= cut * gate * amp
	amp = w.dot(c.hummock_amplitude)
	if amp > 0.0:
		var hm := maxf(_hummock.get_noise_2d(x, z), 0.0)
		h += hm * hm * amp
	amp = w.dot(c.jag_amplitude)
	if amp > 0.0:
		var patch := smoothstep(c.jag_patch.x, c.jag_patch.y, _jag_patch.get_noise_2d(x, z))
		if patch > 0.0:
			var s := maxf(1.0 - absf(_jag.get_noise_2d(x, z)) - c.jag_threshold, 0.0) / (1.0 - c.jag_threshold)
			h += s * s * amp * patch
	return h * calm


# --- Mountain foot (terrain version 5+) ------------------------------------------------------------

## Metres outside the playable ground (0 on it), measured round its corners.
func _beyond(x: float, z: float) -> float:
	var inner := config.world_size * 0.5 - config.rim_margin
	var dx := absf(x) - inner
	var dz := absf(z) - inner
	if dx <= 0.0 and dz <= 0.0:
		return 0.0
	return Vector2(maxf(dx, 0.0), maxf(dz, 0.0)).length()


## Rise of the ground `out` metres beyond the playable square: scree easing up from nothing, a rock face
## that is too steep to stand on anywhere along the edge, and shoulders that lead into the mountains behind
## (MountainRange). Buttresses step forward, gullies cut back; both bend and vary in size.
func _mountain_foot(x: float, z: float, out: float) -> float:
	var c := config
	var bend := _spur_bend.get_noise_2d(x, z) * c.foot_spur_bend
	# 1 on the spine of a buttress, 0 in a gully.
	var spur := clampf(1.0 - absf(_spur.get_noise_2d(x + bend, z - bend)) * 2.4, 0.0, 1.0)
	var swell := clampf(0.5 + 0.8 * _swell.get_noise_2d(x, z), 0.0, 1.0)
	var scree := c.foot_scree_slope * (out - c.foot_scree_ease * (1.0 - exp(-out / c.foot_scree_ease)))
	# Smooth on the very edge, where the coarser backdrop takes over.
	var crag := _rubble.get_noise_2d(x, z) * smoothstep(0.0, c.foot_settle, c.world_size * 0.5 - maxf(absf(x), absf(z)))
	var start := lerpf(c.foot_face_start.y, c.foot_face_start.x, spur) + crag * c.foot_crag
	var width := lerpf(c.foot_face_width.x, c.foot_face_width.y, swell)
	var face := clampf((out - start) / width, 0.0, 1.0)
	var h := scree + smoothstep(0.0, 1.0, face) * lerpf(c.foot_face_height.x, c.foot_face_height.y, swell * 0.6 + spur * 0.4)
	var above := out - start - width
	if above > 0.0:
		h += above * lerpf(c.foot_shoulder_slope.x, c.foot_shoulder_slope.y, spur * (0.4 + 0.6 * swell))
	return h + crag * c.foot_rubble * smoothstep(0.0, 12.0, out)


# --- Pod crash crater (terrain version 3+) ---------------------------------------------------------

## Where the pod's skid ends: the crater centre and the pod frame's ground axes (before any height is
## sampled; the pod POI's height then includes the crater).
func _setup_pod_crater(pod: Vector3, crash: Vector3) -> void:
	_crater_centre = Vector2(pod.x, pod.z)
	_crater_z = Vector2(crash.x - pod.x, crash.z - pod.z).normalized()
	# Basis(UP, yaw) takes +X to (cos yaw, -sin yaw) on the ground, with +Z = (sin yaw, cos yaw).
	_crater_x = Vector2(_crater_z.y, -_crater_z.x)


## Height offset of the crash site the pod ploughed: a tilted bed under the pod, the skid furrow with
## soil berms behind it (+X) and a crescent of bulldozed soil ahead of it (-X). Gentle enough to walk.
func _pod_crater(x: float, z: float) -> float:
	var c := config
	var d := Vector2(x, z) - _crater_centre
	var s := d.dot(_crater_x)
	var t := d.dot(_crater_z)
	var reach := maxf(c.pod_bow_berm.y + c.pod_bow_berm.z, c.pod_furrow_width + c.pod_furrow_berm.y * 2.0)
	if s < -reach or s > c.pod_furrow_length + reach or absf(t) > reach:
		return 0.0
	var r := d.length()
	var outside := 0.0
	if s > 0.0:
		var k := s / c.pod_furrow_length
		var along := (1.0 - smoothstep(0.3, 1.0, k)) * smoothstep(c.pod_furrow_start.x, c.pod_furrow_start.y, s)
		var width := c.pod_furrow_width * lerpf(1.0, c.pod_furrow_taper, minf(k, 1.0))
		var at := absf(t)
		outside -= c.pod_furrow_depth * along * (1.0 - smoothstep(width * 0.35, width, at))
		outside += c.pod_furrow_berm.x * along * _bump(at, width + c.pod_furrow_berm.y * 0.5, c.pod_furrow_berm.y)
	var front := 1.0 - smoothstep(-0.95, -0.1, s / maxf(r, 0.001))
	outside += c.pod_bow_berm.x * front * _bump(r, c.pod_bow_berm.y, c.pod_bow_berm.z)
	# Ploughed soil is lumpy.
	var churn := clampf(absf(outside) / c.pod_furrow_berm.x, 0.0, 1.0)
	if churn > 0.0:
		outside += _detail.get_noise_2d(x * c.pod_crater_roughness_scale, z * c.pod_crater_roughness_scale) \
			* c.pod_crater_roughness * churn
	var bed := -c.pod_crater_depth + s * tan(deg_to_rad(c.pod_tilt_deg))
	return lerpf(outside, bed, 1.0 - smoothstep(c.pod_crater_radius.x, c.pod_crater_radius.y, r))


## Terrain version 4+ mesa: 0 at the noise contour rising to 1 on the top tier. Tier k rises over an
## even width (m) in from the contour where the noise passes threshold + k * mesa_tier_step (distance =
## noise above that level over the noise gradient): a steep rim, a flat ledge or top behind it.
## `m` = mesa noise at (x, z), above the threshold.
func _mesa_profile(x: float, z: float, m: float) -> float:
	var c := config
	var e := c.mesa_gradient_step
	var g := Vector2(_mesa.get_noise_2d(x + e, z) - m, _mesa.get_noise_2d(x, z + e) - m).length() / e
	g = maxf(g, c.mesa_min_gradient)
	var ramp := 0.5 + 0.5 * _mesa_ramp.get_noise_2d(x, z)
	ramp *= ramp
	var width := lerpf(c.mesa_cliff_width.x, c.mesa_cliff_width.y, ramp)
	var tiers := maxi(c.mesa_tiers, 1)
	var a := c.mesa_rim_profile
	var sum := 0.0
	for k in tiers:
		var t := clampf((m - c.mesa_threshold - k * c.mesa_tier_step) / g / width, 0.0, 1.0)
		sum += t * t * ((1.0 + a) - a * t)
	return sum / tiers


## 1 at `centre`, falling smoothly to 0 at `half_width` either side.
static func _bump(v: float, centre: float, half_width: float) -> float:
	var q := clampf(1.0 - pow((v - centre) / half_width, 2.0), 0.0, 1.0)
	return q * q


## Smooth staircase: x in 0..tiers -> same range with flat treads and steps `softness` wide (0.5 = ramp).
static func _terrace(x: float, softness: float) -> float:
	var f := floorf(x)
	return f + smoothstep(0.5 - softness, 0.5 + softness, x - f)


## 0 on POI pads, clearings and footpaths, rising to 1 away from them.
static func _zone_cell(x: float, z: float) -> Vector2i:
	return Vector2i(floori(x / ZONE_CELL), floori(z / ZONE_CELL))


func _index_zones() -> void:
	_pad_bins.clear()
	_calm_bins.clear()
	_path_bins.clear()
	# A segment can only soften terrain inside its padded bounding rectangle.
	for segment in _paths:
		var margin := config.feature_path_blend.y
		var lo := _zone_cell(minf(segment.x, segment.z) - margin, minf(segment.y, segment.w) - margin)
		var hi := _zone_cell(maxf(segment.x, segment.z) + margin, maxf(segment.y, segment.w) + margin)
		for j in range(lo.y, hi.y + 1):
			for i in range(lo.x, hi.x + 1):
				var cell := Vector2i(i, j)
				if not _path_bins.has(cell):
					_path_bins[cell] = []
				_path_bins[cell].append(segment)
	for i in _pads.size():
		var pad := _pads[i]
		_bin_zone(_pad_bins, pad.x, pad.y, pad.z + pad.w, i)
	for zone: Vector3 in _calm:
		_bin_zone(_calm_bins, zone.x, zone.y, zone.z + config.feature_poi_blend.y, zone)
	_zone_indexed = true


func _bin_zone(bins: Dictionary, x: float, z: float, radius: float, entry: Variant) -> void:
	var lo := _zone_cell(x - radius, z - radius)
	var hi := _zone_cell(x + radius, z + radius)
	for j in range(lo.y, hi.y + 1):
		for i in range(lo.x, hi.x + 1):
			var key := Vector2i(i, j)
			if not bins.has(key):
				bins[key] = []
			(bins[key] as Array).append(entry)


func _calm_factor(x: float, z: float) -> float:
	var key := _zone_cell(x, z)
	var paths: Array = _path_bins.get(key, _no_zones) if _zone_indexed else _paths
	var k := 1.0
	if not paths.is_empty():
		k = smoothstep(config.feature_path_blend.x, config.feature_path_blend.y, _segment_distance(x, z, paths))
	if k <= 0.0:
		return 0.0
	var nearby: Array = _calm_bins.get(key, _no_zones) if _zone_indexed else _calm
	for zone: Vector3 in nearby:
		var d := Vector2(x - zone.x, z - zone.y).length() - zone.z
		if d < config.feature_poi_blend.y:
			k = minf(k, smoothstep(config.feature_poi_blend.x, config.feature_poi_blend.y, d))
			if k <= 0.0:
				return 0.0
	return k


## Biome weights for the landforms, bilinear from a coarse cached grid (cheap, and the same on every peer).
func _feature_weights(x: float, z: float) -> Vector4:
	var n := _feature_biome_n
	var cell := config.feature_biome_cell
	var half := config.world_size * 0.5
	var fx := clampf((x + half) / cell, 0.0, n - 1.001)
	var fz := clampf((z + half) / cell, 0.0, n - 1.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var idx := j * n + i
	var a := _feature_biomes[idx].lerp(_feature_biomes[idx + 1], tx)
	var b := _feature_biomes[idx + n].lerp(_feature_biomes[idx + n + 1], tx)
	return a.lerp(b, tz)


func _cache_feature_biomes() -> void:
	var cell := config.feature_biome_cell
	var half := config.world_size * 0.5
	_feature_biome_n = int(ceil(config.world_size / cell)) + 1
	_feature_biomes.resize(_feature_biome_n * _feature_biome_n)
	for j in _feature_biome_n:
		for i in _feature_biome_n:
			var w := _biomes.weights(-half + i * cell, -half + j * cell)
			_feature_biomes[j * _feature_biome_n + i] = w


func _place_pois() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed
	var flat: Dictionary = {}
	flat["crash_site"] = Vector3.ZERO
	flat["pod"] = config.pod_offset
	_setup_pod_crater(flat["pod"], flat["crash_site"])
	for entry: Array in [["grove", config.grove_area], ["ore_field", config.ore_field_area], ["cave", config.cave_area], ["artifact", config.artifact_area]]:
		var area: Rect2 = entry[1]
		flat[entry[0]] = Vector3(rng.randf_range(area.position.x, area.end.x), 0.0, rng.randf_range(area.position.y, area.end.y))
	# Drawn after the original POIs so older worlds keep their layout.
	var aft := config.aft_area
	flat["aft_section"] = Vector3(rng.randf_range(aft.position.x, aft.end.x), 0.0, rng.randf_range(aft.position.y, aft.end.y))
	# The biome map only needs the POIs' x/z; the landforms need it before any height is sampled.
	_biomes.setup(world_seed, flat, config)
	_calm.clear()
	_paths.clear()
	for k: String in ["grove", "ore_field", "cave", "artifact", "aft_section"]:
		var fp: Vector3 = flat[k]
		_paths.append(Vector4(0.0, 0.0, fp.x, fp.z))
	if _features:
		_cache_feature_biomes()
	_pads.clear()
	_pad_heights.clear()
	_pads.append(Vector4(0.0, 0.0, config.crash_flat_radius, config.crash_flat_blend))
	_pad_heights.append(config.crash_flat_height)
	for k: String in ["grove", "ore_field", "artifact"]:
		var p: Vector3 = flat[k]
		_pads.append(Vector4(p.x, p.z, config.poi_flat_radius, config.poi_flat_blend))
		_pad_heights.append(_raw_height(p.x, p.z))
	var cave: Vector3 = flat["cave"]
	_pads.append(Vector4(cave.x, cave.z, config.cave_ring_radius + 4.0, config.poi_flat_blend))
	_pad_heights.append(_raw_height(cave.x, cave.z))
	var aft_p: Vector3 = flat["aft_section"]
	_pads.append(Vector4(aft_p.x, aft_p.z, config.aft_flat_radius, config.poi_flat_blend))
	_pad_heights.append(_raw_height(aft_p.x, aft_p.z))
	_exclusions.clear()
	_exclusions.append(Vector3(0.0, 0.0, config.crash_flat_radius))
	var art: Vector3 = flat["artifact"]
	_exclusions.append(Vector3(art.x, art.z, config.artifact_ring_radius + config.artifact_clear_radius))
	_exclusions.append(Vector3(cave.x, cave.z, config.cave_ring_radius + 6.0))
	_exclusions.append(Vector3(aft_p.x, aft_p.z, config.aft_clear_radius))
	for pad in _pads:
		_calm.append(Vector3(pad.x, pad.y, pad.z + pad.w))
	for ex in _exclusions:
		_calm.append(ex)
	# Heights last, once every calm zone is known.
	_pois.clear()
	for k: String in flat:
		var p: Vector3 = flat[k]
		_pois[k] = Vector3(p.x, get_height(p.x, p.z), p.z)


## How far the natural ground rises above `c` within `radius` (sampled on rings).
func _surround_rise(c: Vector2, radius: float) -> float:
	var h := _raw_height(c.x, c.y)
	var rise := 0.0
	for ring in SURROUND_RINGS:
		var r := radius * float(ring + 1) / float(SURROUND_RINGS)
		for i in SURROUND_SAMPLES:
			var a := TAU * float(i) / float(SURROUND_SAMPLES)
			rise = maxf(rise, _raw_height(c.x + cos(a) * r, c.y + sin(a) * r) - h)
	return rise


## Exploration landmarks: each spec gets the spot (in its distance band from the crash site, clear of
## other POIs and footpaths) that lies deepest in its biome. Adds a terrain pad, a POI and a decor
## exclusion per landmark.
func _place_landmarks() -> void:
	_landmarks.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([world_seed, config.landmark_seed_salt])
	var limit := config.world_size * 0.5 - config.rim_margin
	for spec: LandmarkSpec in config.landmarks:
		var best := Vector2.ZERO
		var best_score := -INF
		var biome := BiomeMap.IDS.find(spec.biome)
		for attempt in config.landmark_attempts:
			var a := rng.randf() * TAU
			var c := Vector2(cos(a), sin(a)) * rng.randf_range(spec.crash_distance.x, spec.crash_distance.y)
			if absf(c.x) > limit - spec.clear_radius or absf(c.y) > limit - spec.clear_radius:
				continue
			if not _is_free_for_landmark(c, spec):
				continue
			var score := 1.0 if biome < 0 else _biomes.weights(c.x, c.y)[biome]
			if spec.max_surround_rise > 0.0 and _surround_rise(c, spec.flat_radius + spec.flat_blend) > spec.max_surround_rise:
				score -= 1.0  # in a hollow: only if no open spot turns up
			if score > best_score:
				best = c
				best_score = score
			if score >= config.landmark_biome_accept:
				break
		if best_score == -INF:
			continue
		if spec.flat_radius > 0.0:
			_pads.append(Vector4(best.x, best.y, spec.flat_radius, spec.flat_blend))
			_pad_heights.append(_raw_height(best.x, best.y) - spec.pad_depth)
			_calm.append(Vector3(best.x, best.y, spec.flat_radius + spec.flat_blend))
		_calm.append(Vector3(best.x, best.y, spec.clear_radius))
		_pois[spec.id] = Vector3(best.x, get_height(best.x, best.y), best.y)
		_exclusions.append(Vector3(best.x, best.y, spec.clear_radius))
		_landmarks.append(spec.id)
	# A landmark's calm zone also calms the ground under earlier POIs nearby: re-sample them all.
	for k: String in _pois:
		var p: Vector3 = _pois[k]
		_pois[k] = Vector3(p.x, get_height(p.x, p.z), p.z)


func _is_free_for_landmark(c: Vector2, spec: LandmarkSpec) -> bool:
	for k: String in _pois:
		var p: Vector3 = _pois[k]
		if c.distance_to(Vector2(p.x, p.z)) < spec.min_poi_distance:
			return false
	return _path_distance(c.x, c.y) > spec.clear_radius + config.path_width
