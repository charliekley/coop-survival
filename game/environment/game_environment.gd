class_name GameEnvironment
extends Node3D
## Terrain, sky, lighting and points of interest for the world. Built deterministically from the
## world seed on every peer (visuals + collision are local; gameplay state is not stored here).
## OWNER: agent F (world/environment).
##
## CONTRACT (other systems rely on these):
##   build(seed)                       - generate terrain/flora. Called once by World.configure().
##   get_height(x, z) -> float         - terrain height (meters) at world x/z.
##   get_spawn_point() -> Vector3      - default player spawn (near the crash site).
##   get_poi(name) -> Vector3          - named points of interest: "crash_site", "pod", "cave",
##                                       "artifact", "ore_field", "grove". Unknown -> crash site.
##   get_poi_names() -> PackedStringArray
##   set_time_of_day(t: float)         - 0..1 (0 = midnight, 0.5 = noon), driven by TimeService.
##   is_in_pod_air(pos) -> bool        - the crashed escape pod is a breathable safe zone.
##   get_world_size() -> float         - playable square side length in meters.

signal built

## Playable area side length in meters (centered on origin).
@export var world_size: float = 640.0
## Heightmap sample spacing in meters.
@export var cell_size: float = 2.0
@export var height_scale: float = 18.0

var world_seed: int = 0
var time_of_day: float = 0.3
var _noise: FastNoiseLite
var _detail: FastNoiseLite
var _pois: Dictionary = {}
var _built: bool = false

@onready var sun: DirectionalLight3D = $Sun
@onready var world_env: WorldEnvironment = $WorldEnvironment


func build(p_seed: int) -> void:
	world_seed = p_seed
	_noise = FastNoiseLite.new()
	_noise.seed = p_seed
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.004
	_noise.fractal_octaves = 4
	_detail = FastNoiseLite.new()
	_detail.seed = p_seed + 7
	_detail.frequency = 0.03
	var rng := RandomNumberGenerator.new()
	rng.seed = p_seed
	_pois = {
		"crash_site": Vector3(0, 0, 0),
		"pod": Vector3(6, 0, 4),
		"grove": Vector3(rng.randf_range(-120, -60), 0, rng.randf_range(40, 110)),
		"ore_field": Vector3(rng.randf_range(60, 140), 0, rng.randf_range(-120, -50)),
		"cave": Vector3(rng.randf_range(-180, -120), 0, rng.randf_range(-160, -100)),
		"artifact": Vector3(rng.randf_range(120, 200), 0, rng.randf_range(80, 160)),
	}
	for k: String in _pois:
		var p: Vector3 = _pois[k]
		_pois[k] = Vector3(p.x, get_height(p.x, p.z), p.z)
	_build_terrain()
	_built = true
	set_time_of_day(time_of_day)
	built.emit()


## Flatten around the crash site so building is easy there.
func get_height(x: float, z: float) -> float:
	if _noise == null:
		return 0.0
	var h := _noise.get_noise_2d(x, z) * height_scale + _detail.get_noise_2d(x, z) * 1.2
	var d := Vector2(x, z).length()
	var flat := clampf((d - 25.0) / 40.0, 0.0, 1.0)
	h = lerpf(0.5, h, flat)
	# Raise the rim so players stay inside the playable square.
	var edge := maxf(absf(x), absf(z)) - (world_size * 0.5 - 40.0)
	if edge > 0.0:
		h += edge * edge * 0.05
	return h


func get_spawn_point() -> Vector3:
	var p: Vector3 = _pois.get("pod", Vector3.ZERO) + Vector3(2, 0, 2)
	return Vector3(p.x, get_height(p.x, p.z) + 1.0, p.z)


func get_poi(poi_name: String) -> Vector3:
	return _pois.get(poi_name, _pois.get("crash_site", Vector3.ZERO))


func get_poi_names() -> PackedStringArray:
	return PackedStringArray(_pois.keys())


func get_world_size() -> float:
	return world_size


func is_in_pod_air(pos: Vector3) -> bool:
	return pos.distance_to(get_poi("pod")) < 6.0


func set_time_of_day(t: float) -> void:
	time_of_day = fposmod(t, 1.0)
	if sun == null:
		return
	# Sun rises at 0.25, noon at 0.5, sets at 0.75.
	var angle := (time_of_day - 0.25) * TAU
	sun.rotation = Vector3(-sin(angle) * PI * 0.5 - 0.05, deg_to_rad(35.0), 0)
	var day := clampf(sin(angle) * 3.0, 0.0, 1.0)
	sun.light_energy = lerpf(0.0, 1.4, day)
	sun.visible = day > 0.01
	var env := world_env.environment
	if env:
		env.ambient_light_energy = lerpf(0.25, 1.0, day)
		env.background_energy_multiplier = lerpf(0.15, 1.0, day)


func _build_terrain() -> void:
	var n := int(world_size / cell_size) + 1
	var half := world_size * 0.5
	var heights := PackedFloat32Array()
	heights.resize(n * n)
	for zi in n:
		for xi in n:
			heights[zi * n + xi] = get_height(-half + xi * cell_size, -half + zi * cell_size)
	# Collision.
	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	body.collision_layer = 1
	var shape := HeightMapShape3D.new()
	shape.map_width = n
	shape.map_depth = n
	shape.map_data = heights
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.scale = Vector3(cell_size, 1.0, cell_size)
	body.add_child(cs)
	add_child(body)
	# Visual mesh (skipped on headless servers/tests).
	if DisplayServer.get_name() == "headless":
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for zi in n:
		for xi in n:
			var h := heights[zi * n + xi]
			var tint := clampf((h + height_scale) / (2.0 * height_scale), 0.0, 1.0)
			st.set_color(Color(0.18, 0.42, 0.44).lerp(Color(0.55, 0.38, 0.62), tint))
			st.set_uv(Vector2(xi, zi) * 0.25)
			st.add_vertex(Vector3(-half + xi * cell_size, h, -half + zi * cell_size))
	for zi in n - 1:
		for xi in n - 1:
			var i := zi * n + xi
			st.add_index(i)
			st.add_index(i + 1)
			st.add_index(i + n)
			st.add_index(i + 1)
			st.add_index(i + n + 1)
			st.add_index(i + n)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "TerrainMesh"
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.95
	mi.material_override = mat
	add_child(mi)
