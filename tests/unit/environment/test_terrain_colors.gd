extends GutTest
## Terrain vertex colours carry the BiomeMap weights the shader blends with (regression: the Rust
## Badlands around the ore field rendered in the meadow's purple upland soil).

const ENV_SCENE: String = "res://game/environment/environment.tscn"
const SEEDS: Array[int] = [2, 5, 1234]
## 8-bit vertex colours on the GPU; the arrays themselves are float.
const TOLERANCE: float = 0.001
const VERTEX_STRIDE: int = 7
const RING_SAMPLES: int = 24
## Badlands must own the ground this close around the ore field, meadow this close to the crash site.
const ORE_FIELD_BADLANDS_RADIUS: float = 40.0
const CRASH_MEADOW_RADIUS: float = 30.0
## Soft-blend check: sample grid (m), neighbour distance (m), and the weight jump that counts as a hard edge.
const GRID_STEP: float = 4.0
const BLEND_STEP: float = 2.0
const HARD_EDGE_STEP: float = 0.1
## The visual blend must have at least this many times fewer steep steps than the gameplay map.
const HARD_EDGE_RATIO: int = 20


func _make_env(world_seed: int) -> GameEnvironment:
	var env := (load(ENV_SCENE) as PackedScene).instantiate() as GameEnvironment
	add_child_autofree(env)
	env.build(world_seed)
	return env


## Chunk grid index (cx, cz) containing world x/z.
func _chunk_of(env: GameEnvironment, p: Vector3, per_chunk: int) -> Vector2i:
	var cfg := env.config
	var half := cfg.world_size * 0.5
	return Vector2i(clampi(int((p.x + half) / cfg.cell_size) / per_chunk, 0, cfg.chunks_per_side - 1),
		clampi(int((p.z + half) / cfg.cell_size) / per_chunk, 0, cfg.chunks_per_side - 1))


func test_vertex_colours_match_biome_weights() -> void:
	for world_seed: int in SEEDS:
		var env := _make_env(world_seed)
		var cfg := env.config
		var heights := TerrainBuilder.sample_heights(env)
		var n := TerrainBuilder.grid_size(cfg)
		var per_chunk := (n - 1) / cfg.chunks_per_side
		var checked := 0
		var bad := 0
		for poi: String in ["ore_field", "crash_site", "grove", "cave"]:
			var c := _chunk_of(env, env.get_poi(poi), per_chunk)
			for step: int in [1, cfg.lod_step]:
				var arrays := TerrainBuilder.chunk_arrays(env, heights, n, c.x * per_chunk, c.y * per_chunk, per_chunk, step)
				var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var cols: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
				assert_eq(cols.size(), verts.size(), "one colour per vertex (skirts included)")
				for k in range(0, verts.size(), VERTEX_STRIDE):
					var v := verts[k]
					var w := env.get_biome_blend(v.x, v.z)
					var col := cols[k]
					checked += 1
					var inside := maxf(absf(v.x), absf(v.z)) < cfg.world_size * 0.5 - cfg.rim_margin - cfg.cell_size
					if absf(col.g - w.y) > TOLERANCE or absf(col.b - w.z) > TOLERANCE or absf(col.a - w.w) > TOLERANCE \
							or (inside and absf(col.r) > TOLERANCE):
						bad += 1
		assert_gt(checked, 1000, "sampled plenty of vertices")
		assert_eq(bad, 0, "seed %d: every sampled vertex colour equals the soft biome blend there (R only on the raised edge)" % world_seed)


func test_ore_field_is_badlands_and_crash_site_meadow() -> void:
	for world_seed: int in SEEDS:
		var env := _make_env(world_seed)
		var ore := env.get_poi("ore_field")
		var not_badlands := 0
		var not_meadow := 0
		for i in RING_SAMPLES:
			var a := TAU * float(i) / float(RING_SAMPLES)
			var dir := Vector3(cos(a), 0.0, sin(a))
			for r: float in [ORE_FIELD_BADLANDS_RADIUS * 0.5, ORE_FIELD_BADLANDS_RADIUS]:
				var p := ore + dir * r
				if env.get_biome_id(p.x, p.z) != "badlands":
					not_badlands += 1
			if env.get_biome_id(dir.x * CRASH_MEADOW_RADIUS, dir.z * CRASH_MEADOW_RADIUS) != "meadow":
				not_meadow += 1
		assert_eq(not_badlands, 0, "seed %d: the ore field's surroundings are badlands, even near the crash site" % world_seed)
		assert_eq(not_meadow, 0, "seed %d: the crash site's surroundings stay meadow" % world_seed)


## The soft visual blend keeps the gameplay biome where that biome clearly dominates, and has no abrupt steps.
func test_soft_blend_agrees_with_gameplay_biomes_and_has_no_hard_edges() -> void:
	var env := _make_env(1234)
	var half := env.config.world_size * 0.5 - env.config.rim_margin
	var clear := 0
	var agree := 0
	var steep_crisp := 0
	var steep_soft := 0
	var x := -half
	while x < half:
		var z := -half
		while z < half:
			var crisp := env.get_biome_weights(x, z)
			var soft := env.get_biome_blend(x, z)
			if maxf(maxf(crisp.x, crisp.y), maxf(crisp.z, crisp.w)) > 0.97:
				clear += 1
				var b := env.get_biome(x, z)
				if soft[b] >= maxf(maxf(soft.x, soft.y), maxf(soft.z, soft.w)):
					agree += 1
			# Change over one terrain cell (2 m): a hard edge jumps by a lot.
			var dc := (env.get_biome_weights(x + BLEND_STEP, z) - crisp).abs()
			var ds := (env.get_biome_blend(x + BLEND_STEP, z) - soft).abs()
			if maxf(maxf(dc.x, dc.y), maxf(dc.z, dc.w)) > HARD_EDGE_STEP:
				steep_crisp += 1
			if maxf(maxf(ds.x, ds.y), maxf(ds.z, ds.w)) > HARD_EDGE_STEP:
				steep_soft += 1
			z += GRID_STEP
		x += GRID_STEP
	assert_gt(clear, 500, "plenty of clear biome ground")
	assert_gt(float(agree) / clear, 0.97, "soft blend keeps the dominant biome (%d/%d)" % [agree, clear])
	assert_gt(steep_crisp, 0, "the gameplay map does have sharp borders")
	assert_lt(steep_soft * HARD_EDGE_RATIO, steep_crisp, "hardly any steep steps in the visual blend (%d vs crisp %d)" % [steep_soft, steep_crisp])
