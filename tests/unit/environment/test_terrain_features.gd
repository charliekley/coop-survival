extends GutTest
## Terrain landforms (hills, mesas, canyons, ridges...) and rock formations: deterministic, calm around
## POIs, every POI reachable on foot from the crash site, solid rocks collide, instance budgets hold.

const ENV_SCENE: String = "res://game/environment/environment.tscn"
const SEEDS: Array[int] = [1234, 7, 31337]
## The player's CharacterBody3D climbs up to 45 degrees; routes must stay under this (some margin).
const MAX_WALK_SLOPE_DEG: float = 40.0
## Coarse grid (meters) of the walkability flood fill.
const WALK_STEP: float = 4.0
## Surface normal Y the ground right at a POI / landmark must have (about 25 degrees).
const POI_MIN_NORMAL_Y: float = 0.9
const POI_CHECK_RADIUS: float = 4.0
## Budgets: solid rock formations per world (each one a collider on every peer).
const MAX_SOLID_ROCKS: int = 1200
const MIN_SOLID_ROCKS: int = 80
## Share of the playable area that must be cliff-steep (the terrain is not just rolling ground) ...
const MIN_STEEP_SHARE: float = 0.01
## ... and the most of it that may be (it stays explorable).
const MAX_STEEP_SHARE: float = 0.2
## Plateau tops (terrain version 4+): sample spacing (m) of the scan, how far (m) in from the rim a top
## counts as "deep", and the share of deep top samples that must be nearly flat (normal Y; canyons and
## outcrops still cut through some tops).
const PLATEAU_SCAN_STEP: float = 6.0
const PLATEAU_PROBE: float = 4.0
const PLATEAU_FLAT_NORMAL_Y: float = 0.93
const PLATEAU_FLAT_SHARE: float = 0.7


func _make_env(world_seed: int, version: int = GameEnvironment.TERRAIN_VERSION) -> GameEnvironment:
	var env := (load(ENV_SCENE) as PackedScene).instantiate() as GameEnvironment
	add_child_autofree(env)
	env.build(world_seed, version)
	return env


func test_heights_deterministic_and_legacy_kept() -> void:
	var a := _make_env(4242)
	var b := _make_env(4242)
	var legacy := _make_env(4242, GameEnvironment.LEGACY_TERRAIN_VERSION)
	var differs := false
	for i in 60:
		var x := -280.0 + 9.5 * i
		var z := 260.0 - 8.7 * i
		assert_eq(a.get_height(x, z), b.get_height(x, z), "same seed -> same height")
		if absf(a.get_height(x, z) - legacy.get_height(x, z)) > 0.5:
			differs = true
	assert_true(differs, "landforms change the ground away from POIs")
	assert_eq(legacy.get_rock_zones().size(), 0, "legacy terrain has no rock formations")
	assert_eq(a.get_poi("grove"), b.get_poi("grove"))


func test_terrain_has_cliffs_but_stays_explorable() -> void:
	var env := _make_env(1234)
	var half := env.get_world_size() * 0.5 - env.config.rim_margin
	var steep := 0
	var total := 0
	var lo := INF
	var hi := -INF
	var x := -half
	while x <= half:
		var z := -half
		while z <= half:
			total += 1
			if env.get_normal_y(x, z) < cos(deg_to_rad(MAX_WALK_SLOPE_DEG + 5.0)):
				steep += 1
			var h := env.get_height(x, z)
			lo = minf(lo, h)
			hi = maxf(hi, h)
			z += WALK_STEP * 2.0
		x += WALK_STEP * 2.0
	var share := float(steep) / total
	assert_gt(share, MIN_STEEP_SHARE, "some cliffs (%.3f)" % share)
	assert_lt(share, MAX_STEEP_SHARE, "mostly walkable (%.3f)" % share)
	assert_gt(hi - lo, 30.0, "real relief inside the playable area")


func test_pois_and_landmarks_on_calm_ground() -> void:
	for s in SEEDS:
		var env := _make_env(s)
		for id: String in env.get_poi_names():
			var p := env.get_poi(id)
			assert_almost_eq(p.y, env.get_height(p.x, p.z), 0.001, "%s sits on terrain (seed %d)" % [id, s])
			for k in 8:
				var a := TAU * k / 8.0
				var ny := env.get_normal_y(p.x + cos(a) * POI_CHECK_RADIUS, p.z + sin(a) * POI_CHECK_RADIUS)
				assert_gt(ny, POI_MIN_NORMAL_Y, "%s flat enough (seed %d)" % [id, s])


func test_every_poi_reachable_on_foot_from_the_pod() -> void:
	for s in SEEDS:
		var env := _make_env(s)
		var reached := _flood_fill(env, env.get_poi("pod"))
		for id: String in env.get_poi_names():
			assert_true(_is_reached(env, reached, env.get_poi(id)), "%s reachable on foot (seed %d)" % [id, s])


func test_solid_rocks_collide_and_stay_within_budget() -> void:
	var env := _make_env(2024)
	var counts := env.get_rock_counts()
	var zones := env.get_rock_zones()
	assert_between(zones.size(), MIN_SOLID_ROCKS, MAX_SOLID_ROCKS, "solid rocks %s" % counts)
	for spec: RockSpec in env.config.rocks:
		if spec.collision != RockSpec.CollisionKind.NONE and spec.placement != RockSpec.Placement.LANDMARK:
			assert_gt(int(counts.get(spec.id, 0)), 0, "%s placed" % spec.id)
	await wait_physics_frames(3)
	var space := env.get_world_3d().direct_space_state
	var hits := 0
	var checked := 0
	for zone: Vector3 in zones:
		if zone.z < 1.5:
			continue
		checked += 1
		var ground := env.get_height(zone.x, zone.y)
		var q := PhysicsRayQueryParameters3D.create(Vector3(zone.x, ground + 60.0, zone.y), Vector3(zone.x, ground - 20.0, zone.y), 1)
		var hit := space.intersect_ray(q)
		if not hit.is_empty() and (hit["position"] as Vector3).y > ground + 0.3:
			hits += 1
		if checked >= 40:
			break
	assert_gt(checked, 10, "enough big rocks to test")
	assert_gt(float(hits) / checked, 0.8, "rays from above hit the rock, not the ground (%d/%d)" % [hits, checked])


func test_rocks_keep_clear_of_build_area_and_paths() -> void:
	var env := _make_env(99)
	for zone: Vector3 in env.get_rock_zones():
		assert_gt(Vector2(zone.x, zone.y).length(), env.config.crash_flat_radius, "no rock in the crash build area")
		assert_true(env.get_path_mask(zone.x, zone.y) < 0.5, "no rock on a footpath")


func test_low_preset_keeps_rocks_light() -> void:
	var low := load(GraphicsPresets.PRESET_DIR + "low.tres") as GraphicsPresetData
	var high := load(GraphicsPresets.PRESET_DIR + "high.tres") as GraphicsPresetData
	assert_lt(low.rock_detail_density, high.rock_detail_density, "Low draws fewer scree rocks")
	assert_false(low.rock_shadows, "Low: rocks cast no shadows")


func test_plateau_mesas_flat_topped_and_v3_saves_keep_their_ground() -> void:
	var v4 := _make_env(1234, GameEnvironment.PLATEAU_TERRAIN_VERSION)
	var v3 := _make_env(1234, GameEnvironment.POD_CRATER_TERRAIN_VERSION)
	assert_gte(GameEnvironment.TERRAIN_VERSION, GameEnvironment.PLATEAU_TERRAIN_VERSION)
	assert_false(v3._plateaus, "a v3 save keeps the old noise-shaped mesas")
	for id: String in v4.get_poi_names():
		var p := v4.get_poi(id)
		assert_almost_eq(v4.get_height(p.x, p.z), v3.get_height(p.x, p.z), 0.01, "%s ground unchanged" % id)
	var half := v4.get_world_size() * 0.5 - v4.config.rim_margin
	var reshaped := 0
	var deep := 0
	var flat := 0
	var x := -half
	while x <= half:
		var z := -half
		while z <= half:
			if absf(v4.get_height(x, z) - v3.get_height(x, z)) > 0.5:
				reshaped += 1
			if _is_deep_plateau(v4, x, z):
				deep += 1
				if v4.get_normal_y(x, z) >= PLATEAU_FLAT_NORMAL_Y:
					flat += 1
			z += PLATEAU_SCAN_STEP
		x += PLATEAU_SCAN_STEP
	assert_gt(reshaped, 0, "version 4 reshapes the mesas")
	assert_gt(deep, 10, "the world has plateau tops")
	assert_gt(float(flat) / maxf(deep, 1.0), PLATEAU_FLAT_SHARE, "plateau tops are flat, not domed")


## Badlands mesa noise above the threshold and the plateau profile at full height here and all round.
func _is_deep_plateau(env: GameEnvironment, x: float, z: float) -> bool:
	if env._calm_factor(x, z) < 1.0 or env.get_biome_weights(x, z).z < 0.5:
		return false
	for o: Vector2 in [Vector2.ZERO, Vector2(PLATEAU_PROBE, 0), Vector2(-PLATEAU_PROBE, 0), Vector2(0, PLATEAU_PROBE),
			Vector2(0, -PLATEAU_PROBE)]:
		var m := env._mesa.get_noise_2d(x + o.x, z + o.y)
		if m <= env.config.mesa_threshold or env._mesa_profile(x + o.x, z + o.y, m) < 1.0:
			return false
	return true


func test_old_saves_keep_legacy_terrain() -> void:
	var migrated := SaveMigrations.migrate({"schema_version": 1, "world": {"info": {"seed": 5}}, "systems": {}})
	assert_eq(int(migrated["world"]["info"]["terrain_version"]), GameEnvironment.LEGACY_TERRAIN_VERSION)
	var fresh := SaveMigrations.migrate({"schema_version": 1, "world": {"info": {"seed": 5, "terrain_version": 2}}, "systems": {}})
	assert_eq(int(fresh["world"]["info"]["terrain_version"]), 2, "explicit version kept")


# --- helpers --------------------------------------------------------------------------------------

func _grid_n(env: GameEnvironment) -> int:
	return int((env.get_world_size() - 2.0 * env.config.rim_margin) / WALK_STEP) + 1


func _cell(env: GameEnvironment, p: Vector3) -> Vector2i:
	var half := env.get_world_size() * 0.5 - env.config.rim_margin
	var n := _grid_n(env)
	return Vector2i(clampi(roundi((p.x + half) / WALK_STEP), 0, n - 1), clampi(roundi((p.z + half) / WALK_STEP), 0, n - 1))


## Cells reachable from `from` moving between grid neighbours no steeper than MAX_WALK_SLOPE_DEG,
## also checked at the midpoint (so a cliff between two samples cannot be skipped).
func _flood_fill(env: GameEnvironment, from: Vector3) -> PackedByteArray:
	var half := env.get_world_size() * 0.5 - env.config.rim_margin
	var n := _grid_n(env)
	var hts := PackedFloat32Array()
	hts.resize(n * n)
	for j in n:
		for i in n:
			hts[j * n + i] = env.get_height(-half + i * WALK_STEP, -half + j * WALK_STEP)
	var max_rise := tan(deg_to_rad(MAX_WALK_SLOPE_DEG)) * WALK_STEP * 0.5
	var seen := PackedByteArray()
	seen.resize(n * n)
	var c0 := _cell(env, from)
	var queue: Array[int] = [c0.y * n + c0.x]
	seen[c0.y * n + c0.x] = 1
	while not queue.is_empty():
		var c: int = queue.pop_back()
		var ci := c % n
		var cj := c / n
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var ni := ci + d.x
			var nj := cj + d.y
			if ni < 0 or nj < 0 or ni >= n or nj >= n:
				continue
			var k := nj * n + ni
			if seen[k] == 1:
				continue
			var mid := env.get_height(-half + (ci + d.x * 0.5) * WALK_STEP, -half + (cj + d.y * 0.5) * WALK_STEP)
			if absf(mid - hts[c]) > max_rise or absf(hts[k] - mid) > max_rise:
				continue
			seen[k] = 1
			queue.append(k)
	return seen


func _is_reached(env: GameEnvironment, seen: PackedByteArray, p: Vector3) -> bool:
	var c := _cell(env, p)
	var n := _grid_n(env)
	# The POI itself may sit on a solid prop; any cell right next to it counts.
	for dj in range(-1, 2):
		for di in range(-1, 2):
			var i := clampi(c.x + di, 0, n - 1)
			var j := clampi(c.y + dj, 0, n - 1)
			if seen[j * n + i] == 1:
				return true
	return false


func test_solid_models_use_baked_collision() -> void:
	var cfg := load("res://game/environment/environment_config.tres") as EnvironmentConfig
	var models: Array[String] = [PoiBuilder.BOULDER_MODEL]
	for spec: RockSpec in cfg.rocks:
		if spec.collision == RockSpec.CollisionKind.CONVEX:
			models.append(spec.mesh_path)
	for path in models:
		var meshes := FloraScatter.load_model_meshes(path)
		assert_false(meshes.is_empty())
		for mesh in meshes:
			var shape := RockScatter.convex_hull(mesh)
			assert_same(shape, RockScatter.convex_hull(mesh), path)
			assert_gt(shape.points.size(), 3)
