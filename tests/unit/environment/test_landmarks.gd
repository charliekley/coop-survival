extends GutTest
## Exploration landmarks: deterministic, in their biome, apart from other POIs, solid, and they never
## move the original POIs of older worlds.

const ENV_SCENE: String = "res://game/environment/environment.tscn"
const SEEDS: Array[int] = [3, 1234, 90210, 7, 42, 2024]
const ORIGINAL_POIS: Array[String] = ["crash_site", "pod", "grove", "ore_field", "cave", "artifact", "aft_section"]
const EXPECTED: Array[String] = ["monolith", "ruin_ring", "fossil", "geyser_field", "glow_pool", "lost_pod"]
## The lost pod must rise at least this far (m) above the ground, near and far terrain alike.
const LOST_POD_MIN_HEIGHT: float = 2.5
## Nor sit in a hollow: the ground around it rises at most this far (m) above it.
const LOST_POD_MAX_SURROUND: float = 4.0


func _make_env(world_seed: int, cfg: EnvironmentConfig = null) -> GameEnvironment:
	var env := (load(ENV_SCENE) as PackedScene).instantiate() as GameEnvironment
	if cfg != null:
		env.config = cfg
	add_child_autofree(env)
	env.build(world_seed)
	return env


func test_landmarks_are_placed_in_their_biome() -> void:
	for world_seed: int in SEEDS:
		var env := _make_env(world_seed)
		var placed := env.get_landmarks()
		for id: String in EXPECTED:
			assert_true(placed.has(id), "seed %d places %s" % [world_seed, id])
		for id: String in placed:
			var spec := env.get_landmark_spec(id)
			var p := env.get_poi(id)
			assert_true(env.get_poi_names().has(id), "%s is a POI" % id)
			if not spec.biome.is_empty():
				assert_eq(env.get_biome_id(p.x, p.z), spec.biome, "seed %d: %s stands in the %s" % [world_seed, id, spec.biome])
			var d := Vector2(p.x, p.z).length()
			assert_between(d, spec.crash_distance.x, spec.crash_distance.y, "%s within its distance band" % id)
			assert_lt(maxf(absf(p.x), absf(p.z)), env.get_world_size() * 0.5 - env.config.rim_margin, "%s inside the playable area" % id)
			assert_almost_eq(p.y, env.get_height(p.x, p.z), 0.01, "%s sits on the terrain" % id)
			assert_false(env.is_clear_for_decor(p.x, p.z), "no flora or boulders inside %s" % id)
			for other: String in env.get_poi_names():
				if other == id or other == "pod":
					continue
				var q := env.get_poi(other)
				assert_gt(Vector2(p.x - q.x, p.z - q.z).length(), spec.min_poi_distance - 0.01, "%s keeps away from %s" % [id, other])


func test_landmarks_are_deterministic() -> void:
	var a := _make_env(1234)
	var b := _make_env(1234)
	var c := _make_env(4321)
	var moved := 0
	for id: String in a.get_landmarks():
		assert_eq(a.get_poi(id), b.get_poi(id), "same seed, same %s" % id)
		if a.get_poi(id).distance_to(c.get_poi(id)) > 1.0:
			moved += 1
	assert_gt(moved, 3, "other seeds put landmarks elsewhere")


func test_landmarks_never_move_original_pois() -> void:
	var bare := (load("res://game/environment/environment_config.tres") as EnvironmentConfig).duplicate() as EnvironmentConfig
	bare.landmarks = []
	for world_seed: int in SEEDS:
		var with_lm := _make_env(world_seed)
		var without := _make_env(world_seed, bare)
		assert_eq(without.get_landmarks().size(), 0)
		for id: String in ORIGINAL_POIS:
			assert_eq(with_lm.get_poi(id), without.get_poi(id), "seed %d: %s unchanged" % [world_seed, id])
		for i in 20:
			var x := -200.0 + i * 20.0
			assert_eq(with_lm.get_biome(x, -x * 0.6), without.get_biome(x, -x * 0.6), "biomes unchanged")


func test_landmarks_collide_headless() -> void:
	var env := _make_env(2024)
	await wait_physics_frames(3)
	var space := env.get_world_3d().direct_space_state
	for id: String in ["monolith", "ruin_ring", "lost_pod"]:
		var p := env.get_poi(id)
		var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 80, 0), p + Vector3(0, -20, 0), 1)
		var hit := space.intersect_ray(q)
		assert_false(hit.is_empty(), "%s collides" % id)
		if not hit.is_empty():
			assert_gt((hit["position"] as Vector3).y, p.y + 0.2, "%s stands above the ground" % id)


## Terrain height as the distant (coarse LOD) terrain mesh draws it: the two triangles of its grid cell.
func _lod_height(env: GameEnvironment, x: float, z: float) -> float:
	var cfg := env.config
	var half := cfg.world_size * 0.5
	var step := cfg.cell_size * cfg.lod_step
	var gx := floorf((x + half) / step) * step - half
	var gz := floorf((z + half) / step) * step - half
	var fx := (x - gx) / step
	var fz := (z - gz) / step
	var h00 := env.get_height(gx, gz)
	var h10 := env.get_height(gx + step, gz)
	var h01 := env.get_height(gx, gz + step)
	var h11 := env.get_height(gx + step, gz + step)
	# Triangles (a, a+1, a+side) and (a+1, a+side+1, a+side), as TerrainBuilder.chunk_arrays.
	if fx + fz <= 1.0:
		return h00 + (h10 - h00) * fx + (h01 - h00) * fz
	return h11 + (h01 - h11) * (1.0 - fx) + (h10 - h11) * (1.0 - fz)


func test_lost_pod_uses_the_pod_model_and_stands_clear_of_the_terrain() -> void:
	var spec: LandmarkSpec = null
	for s: LandmarkSpec in (load("res://game/environment/environment_config.tres") as EnvironmentConfig).landmarks:
		if s.id == "lost_pod":
			spec = s
	assert_not_null(spec)
	assert_true(ResourceLoader.exists(spec.model_path), "lost pod model exists")
	var meshes := PropModel.load_meshes(spec.model_path)
	assert_true(meshes.has("Pod") and meshes.has(PropModel.COLLISION_MESH), "pod.py model with its collision")
	for world_seed: int in SEEDS:
		var env := _make_env(world_seed)
		var p := env.get_poi("lost_pod")
		var holder := env.find_child(LandmarkBuilder.HOLDER_PREFIX + "lost_pod", true, false) as Node3D
		var body := holder.get_node("Body") as StaticBody3D
		var shape := (body.get_child(0) as CollisionShape3D).shape as ConcavePolygonShape3D
		var top := -INF
		for v: Vector3 in shape.get_faces():
			top = maxf(top, (body.global_transform * v).y)
		var lod := -INF
		for r: float in [0.0, 4.0, 8.0]:
			for i in 8:
				var a := TAU * i / 8.0
				lod = maxf(lod, _lod_height(env, p.x + cos(a) * r, p.z + sin(a) * r))
		var rise := -INF
		for r: float in [14.0, 20.0, 26.0, 32.0, 38.0]:
			for i in 16:
				var a := TAU * i / 16.0
				rise = maxf(rise, env.get_height(p.x + cos(a) * r, p.z + sin(a) * r) - p.y)
		gut.p("seed %d: pod top %.2f above ground, %.2f above far terrain, ring rise %.2f" % [world_seed, top - p.y, top - lod, rise])
		assert_gt(top - p.y, LOST_POD_MIN_HEIGHT, "seed %d: the pod stands out of the ground" % world_seed)
		assert_gt(top - lod, LOST_POD_MIN_HEIGHT, "seed %d: the far terrain mesh does not swallow it" % world_seed)
		assert_lt(rise, LOST_POD_MAX_SURROUND, "seed %d: not hidden in a hollow" % world_seed)
