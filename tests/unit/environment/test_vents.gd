extends GutTest
## Thermal vent fields: seeded, deep in the badlands, clear of POIs/landmarks, queryable.

const ENV_SCENE: String = "res://game/environment/environment.tscn"
const SEEDS: Array[int] = [1234, 7, 31337]


func _make_env(world_seed: int) -> GameEnvironment:
	var env := (load(ENV_SCENE) as PackedScene).instantiate() as GameEnvironment
	add_child_autofree(env)
	env.build(world_seed)
	return env


func test_vent_fields_in_the_badlands_clear_of_pois() -> void:
	for s in SEEDS:
		var env := _make_env(s)
		var fields := env.get_vent_fields()
		var sites := env.get_vent_sites()
		assert_gt(fields.size(), 0, "vent fields (seed %d)" % s)
		assert_gte(sites.size(), fields.size(), "vents (seed %d)" % s)
		for f: Vector3 in fields:
			assert_eq(env.get_biome_id(f.x, f.z), "badlands", "field in the badlands (seed %d)" % s)
			for id: String in env.get_poi_names():
				var p := env.get_poi(id)
				assert_gt(Vector2(p.x - f.x, p.z - f.z).length(), env.vent_config.poi_clearance - 0.01,
						"field clear of %s (seed %d)" % [id, s])
		for v: Vector3 in sites:
			assert_almost_eq(v.y, env.get_height(v.x, v.z), 0.001, "vent on the ground")
			assert_true(env.is_near_vent(v + Vector3(1.0, 0.0, 0.0), 2.0))


func test_vents_deterministic_and_queries() -> void:
	var a := _make_env(4242)
	var b := _make_env(4242)
	assert_eq(a.get_vent_sites(), b.get_vent_sites(), "same seed -> same vents")
	assert_false(a.is_near_vent(a.get_poi("pod"), 4.0), "no heat at the pod")
	assert_false(a.is_near_vent(a.get_poi("crash_site"), 4.0), "no heat at the crash site")


## The scorched ground is a world-space map the terrain shader samples: dark at every vent, clean far away.
func test_scorch_map_is_dark_at_vents_and_clean_elsewhere() -> void:
	var env := _make_env(1234)
	var vents: VentFields = env._vents
	var img := vents.build_scorch_image(env)
	var cell := env.vent_config.scorch_cell
	assert_eq(img.get_width(), int(ceil(env.get_world_size() / cell)), "covers the world")
	var corner := vents.scorch_corner(env)
	for s: Vector3 in env.get_vent_sites():
		var px := Vector2i(int((s.x - corner.x) / cell), int((s.z - corner.y) / cell))
		assert_gt(img.get_pixelv(px).r, 0.4, "charred at a vent")
	var pod := env.get_poi("pod")
	assert_eq(img.get_pixelv(Vector2i(int((pod.x - corner.x) / cell), int((pod.z - corner.y) / cell))).r, 0.0, "clean at the pod")
