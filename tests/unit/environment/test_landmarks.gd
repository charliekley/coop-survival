extends GutTest
## Exploration landmarks: deterministic, in their biome, apart from other POIs, solid, and they never
## move the original POIs of older worlds.

const ENV_SCENE: String = "res://game/environment/environment.tscn"
const SEEDS: Array[int] = [3, 1234, 90210]
const ORIGINAL_POIS: Array[String] = ["crash_site", "pod", "grove", "ore_field", "cave", "artifact", "aft_section"]
const EXPECTED: Array[String] = ["monolith", "ruin_ring", "fossil", "geyser_field", "glow_pool", "lost_pod"]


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
