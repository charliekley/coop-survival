extends GutTest
## Ground cover (GrassField / GrassMask) and flora grounding: preset values, where grass may grow
## (biomes, slopes, rocks, POIs, worn ground, foundations), instance budgets per preset, and the
## grounded flora transforms.

const ENV_SCENE: String = "res://game/environment/environment.tscn"
const GRASS_CONFIG: String = "res://game/environment/grass_config.tres"
## Worst-case clumps around the camera per preset (each clump = blades_per_clump blades).
const MAX_INSTANCES: Dictionary = {"low": 9000, "medium": 45000, "high": 90000}
## Most chunks (draw calls before frustum culling) around one camera.
const MAX_CHUNKS: Dictionary = {"low": 16, "medium": 40, "high": 80}
## Baking the mask must stay a small part of world load (ms; generous for slow CI machines).
const MAX_BAKE_MS: int = 6000
const SEED: int = 1234

var _env: GameEnvironment
var _mask: GrassMask
var _cfg: GrassConfig


func before_all() -> void:
	_env = (load(ENV_SCENE) as PackedScene).instantiate() as GameEnvironment
	add_child(_env)
	_env.build(SEED)
	_cfg = load(GRASS_CONFIG) as GrassConfig
	_mask = GrassMask.new()
	var t0 := Time.get_ticks_msec()
	_mask.build(_env, TerrainBuilder.sample_heights(_env), _cfg)
	var ms := Time.get_ticks_msec() - t0
	gut.p("grass mask bake: %d ms (%d texels)" % [ms, _mask.size * _mask.size])
	assert_lt(ms, MAX_BAKE_MS, "mask bake time")


func after_all() -> void:
	_env.free()


func test_presets_scale_grass() -> void:
	var low := GraphicsPresets.load_preset("low")
	var med := GraphicsPresets.load_preset("medium")
	var high := GraphicsPresets.load_preset("high")
	assert_lt(low.grass_density, med.grass_density, "Low: fewer clumps")
	assert_lte(med.grass_density, high.grass_density)
	assert_lt(low.grass_radius, med.grass_radius, "Low: smaller radius")
	assert_lt(med.grass_radius, high.grass_radius)
	assert_false(low.grass_shadows, "Low: grass casts no shadows")
	assert_false(med.grass_shadows, "Medium: grass casts no shadows")
	assert_true(high.grass_shadows)


func test_instance_budget_per_preset() -> void:
	var last := 0
	for id: String in GraphicsPresets.PRESET_IDS:
		var p := GraphicsPresets.load_preset(id)
		var b := GrassField.budget(_cfg, p.grass_density, p.grass_radius)
		gut.p("grass %s: %d clumps, %d chunks, %d triangles" % [id, b["instances"], b["chunks"], b["triangles"]])
		assert_gt(int(b["instances"]), last, "%s draws more than the preset below" % id)
		assert_lt(int(b["instances"]), int(MAX_INSTANCES[id]), "%s clump budget" % id)
		assert_lt(int(b["chunks"]), int(MAX_CHUNKS[id]), "%s chunk budget" % id)
		var full_detail := int(b["instances"]) * _cfg.blades_per_clump * (2 * _cfg.blade_segments - 1)
		assert_lt(int(b["triangles"]), full_detail, "%s distant clumps use fewer triangles" % id)
		last = int(b["instances"])
	assert_eq(int(GrassField.budget(_cfg, 0.0, 30.0)["instances"]), 0, "density 0 = off")


func test_plan_chunks_cover_the_radius() -> void:
	var r := 30.0
	var plan := GrassField.plan_chunks(_cfg, Vector2(5.0, -3.0), r)
	var dense := 0
	for p: Vector3i in plan:
		var c := Vector2((p.x + 0.5) * _cfg.chunk_size, (p.y + 0.5) * _cfg.chunk_size)
		assert_lt(c.distance_to(Vector2(5.0, -3.0)), r + _cfg.chunk_size, "no chunk beyond the radius")
		dense += p.z
	assert_gt(dense, 0, "dense chunks around the camera")
	assert_lt(dense, plan.size(), "sparse chunks further out")
	# Every point within the radius is inside some planned chunk.
	for k in 64:
		var a := float(k) * 2.4
		var q := Vector2(5.0, -3.0) + Vector2(cos(a), sin(a)) * r * fmod(float(k) * 0.37, 1.0)
		var key := Vector3i(floori(q.x / _cfg.chunk_size), floori(q.y / _cfg.chunk_size), 0)
		var found := false
		for p: Vector3i in plan:
			found = found or (p.x == key.x and p.y == key.y)
		assert_true(found, "point %s covered" % q)


## The slope of the rendered terrain mesh (the height grid), as the grass shader sees it.
func test_no_grass_on_steep_slopes() -> void:
	var heights := TerrainBuilder.sample_heights(_env)
	var n := TerrainBuilder.grid_size(_env.config)
	var c := _env.config.cell_size
	var half := _env.get_world_size() * 0.5
	var steep := 0
	for j in range(1, n - 1, 3):
		for i in range(1, n - 1, 3):
			var dx := heights[j * n + i - 1] - heights[j * n + i + 1]
			var dz := heights[(j - 1) * n + i] - heights[(j + 1) * n + i]
			if Vector3(dx, 2.0 * c, dz).normalized().y < _cfg.slope_cut.x:
				steep += 1
				var x := -half + i * c
				var z := -half + j * c
				assert_eq(_mask.density_at(x, z), 0.0, "no grass on the cliff at %.0f, %.0f" % [x, z])
	assert_gt(steep, 0, "the world has steep slopes to test")


func test_density_follows_biomes() -> void:
	var totals := PackedFloat32Array([0, 0, 0, 0])
	var counts := PackedInt32Array([0, 0, 0, 0])
	var half := _env.get_world_size() * 0.5 - _env.config.rim_margin
	var x := -half
	while x < half:
		var z := -half
		while z < half:
			var w := _env.get_biome_weights(x, z)
			for b in 4:
				if w[b] > 0.95:
					totals[b] += _mask.density_at(x, z)
					counts[b] += 1
			z += 5.0
		x += 5.0
	var avg := PackedFloat32Array()
	for b in 4:
		assert_gt(counts[b], 0, "%s sampled" % BiomeMap.IDS[b])
		avg.append(totals[b] / maxf(counts[b], 1.0))
	gut.p("grass density by biome: %s" % [avg])
	assert_gt(avg[0], avg[2], "meadow lusher than badlands")
	assert_gt(avg[1], avg[2], "grove lusher than badlands")
	assert_gt(avg[2], avg[3], "badlands tufts beat the barrens")
	assert_lt(avg[3], 0.06, "almost nothing in the barrens")
	# Deep in the barrens (its home POI area) there is essentially no grass.
	var cave := _env.get_poi("cave")
	assert_almost_eq(_mask.density_at(cave.x, cave.z), 0.0, 0.01, "bare at the cave")


func test_keepouts_rocks_pod_and_paths() -> void:
	var pod := _env.get_poi("pod")
	assert_eq(_mask.density_at(pod.x, pod.z), 0.0, "nothing inside the pod")
	var crash := _env.get_poi("crash_site")
	assert_eq(_mask.density_at(crash.x, crash.z), 0.0, "burnt crash site")
	for r: Vector3 in _env.get_rock_zones().slice(0, 40):
		assert_eq(_mask.density_at(r.x, r.y), 0.0, "no grass through a rock formation")
	var seg: Vector4 = _env.get_path_segments()[0]
	var mid := Vector2(seg.x, seg.y).lerp(Vector2(seg.z, seg.w), 0.6)
	var near := _mask.density_at(mid.x, mid.y)
	assert_lt(near, 0.2, "the footpath is (nearly) bare")


func test_foundation_clears_and_restores() -> void:
	var p := Vector2.ZERO
	var best := 0.0
	for k in 200:
		var q := Vector2(cos(k * 1.3), sin(k * 1.3)) * (60.0 + k)
		var d := _mask.density_at(q.x, q.y)
		if d > best:
			best = d
			p = q
	assert_gt(best, 0.3, "found a grassy spot")
	_mask.add_keepout(p.x, p.y, 3.0)
	assert_eq(_mask.density_at(p.x, p.y), 0.0, "foundation clears the grass")
	_mask.remove_keepout(p.x, p.y)
	assert_almost_eq(_mask.density_at(p.x, p.y), best, 0.001, "removing it brings the grass back")


func test_worn_ground_hook() -> void:
	var worn := WornEnv.new()
	var m := GrassMask.new()
	# Same rules, plus a wear function: fully worn ground is bare (scaled by path_clear).
	m.build(_env, TerrainBuilder.sample_heights(_env), _cfg)
	m._env = worn
	worn.real = _env
	m.refresh_all()
	var x := 80.0
	var z := 80.0
	assert_almost_eq(m.density_at(x, z), m.base_density[m._index(x, z)] * (1.0 - _cfg.path_clear), 0.001)
	worn.free()


func test_clump_mesh_contract() -> void:
	var mesh := GrassField.make_clump_mesh(_cfg.blades_per_clump, _cfg.blade_segments, SEED)
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	assert_eq(verts.size(), _cfg.blades_per_clump * (_cfg.blade_segments * 2 + 1))
	assert_eq(idx.size() / 3, _cfg.blades_per_clump * (_cfg.blade_segments * 2 - 1))
	for v: Vector3 in verts:
		assert_between(v.y, 0.0, 1.0, "t along the blade")
		assert_lte(Vector2(v.x, v.z).length(), 1.0, "roots on the unit disc")


func test_grounded_flora_transform() -> void:
	var spec := FloraSpec.new()
	spec.tilt_follow = 0.5
	spec.tilt_jitter_deg = 0.0
	spec.height_jitter = 0.0
	var n := Vector3(0.5, 1.0, 0.0).normalized()
	var rng := RandomNumberGenerator.new()
	var t := FloraScatter.grounded_transform(spec, n, 0.3, 2.0, Vector3(1, 5, 2), rng)
	var up := t.basis.y.normalized()
	var tilt := rad_to_deg(Vector3.UP.angle_to(up))
	var slope := rad_to_deg(Vector3.UP.angle_to(n))
	assert_almost_eq(tilt, slope * 0.5, 3.0, "leans about half-way with the slope")
	assert_lt(t.origin.y, 5.0 - spec.sink * 2.0 + 0.0001, "sunk into the ground")
	assert_almost_eq(t.basis.get_scale().x, 2.0, 0.001)
	spec.height_jitter = 0.3
	var heights: Array[float] = []
	for k in 8:
		heights.append(FloraScatter.grounded_transform(spec, Vector3.UP, 0.0, 1.0, Vector3.ZERO, rng).basis.get_scale().y)
	assert_gt(heights.max() - heights.min(), 0.05, "height varies plant to plant")


## A stand-in environment whose ground is completely worn.
class WornEnv:
	extends GameEnvironment
	var real: GameEnvironment

	func get_wear(_x: float, _z: float) -> float:
		return 1.0


func test_spatial_index_preserves_terrain() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var worst := 0.0
	for i in 1000:
		var x := rng.randf_range(-320.0, 320.0)
		var z := rng.randf_range(-320.0, 320.0)
		var indexed := _env.get_height(x, z)
		_env._zone_indexed = false
		worst = maxf(worst, absf(indexed - _env.get_height(x, z)))
		_env._zone_indexed = true
	assert_eq(worst, 0.0, "the same world and saves must still line up")
