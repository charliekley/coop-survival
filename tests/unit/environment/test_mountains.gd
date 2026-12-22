extends GutTest
## The mountains round the map: old saves keep their exact ground, new worlds get a natural foot nobody can
## climb, and the range behind it (looks only) joins the edge and leaves the horizon giant in view.

const ENV_SCENE: String = "res://game/environment/environment.tscn"
const SEEDS: Array[int] = [1234, 7, 31337]
## Player: steepest ground they can walk (45 degrees) and how high a jump gets them.
const WALK_SLOPE: float = 1.0
const JUMP_UP: float = 1.6
## How far a sprint jump carries upwards, in grid cells.
const LEAP_CELLS: int = 3
## Heights of a version 4 world, seed 4242, taken before version 5 existed: x, z, height.
const V4_GROUND: Array[Vector3] = [
	Vector3(0, 0, 0.50000), Vector3(120, -80, -4.71671), Vector3(-200, 150, 9.05431), Vector3(240, 240, -1.70563),
	Vector3(-270, 30, -0.16218), Vector3(285, 10, 7.18710), Vector3(300, -120, 25.01325), Vector3(312, 200, 30.26136),
	Vector3(-318, -40, 74.26786), Vector3(90, 319, 96.67767), Vector3(-150, -300, 27.12122), Vector3(310, 310, 69.38248),
	Vector3(-306, 298, 51.00907), Vector3(20, -314, 63.74872),
]


func _make_env(world_seed: int, version: int = GameEnvironment.TERRAIN_VERSION) -> GameEnvironment:
	var env := (load(ENV_SCENE) as PackedScene).instantiate() as GameEnvironment
	add_child_autofree(env)
	env.build(world_seed, version)
	return env


func test_version_4_saves_keep_their_ground() -> void:
	var env := _make_env(4242, GameEnvironment.PLATEAU_TERRAIN_VERSION)
	assert_false(env.has_mountain_foot())
	for p in V4_GROUND:
		assert_almost_eq(env.get_height(p.x, p.y), p.z, 0.001, "ground at %.0f, %.0f" % [p.x, p.y])


func test_playable_ground_is_the_same_as_in_version_4() -> void:
	for s in SEEDS:
		var now := _make_env(s)
		var before := _make_env(s, GameEnvironment.PLATEAU_TERRAIN_VERSION)
		assert_true(now.has_mountain_foot())
		var inner := now.get_world_size() * 0.5 - now.config.rim_margin
		var moved := 0
		var x := -inner
		while x <= inner:
			var z := -inner
			while z <= inner:
				if now.get_height(x, z) != before.get_height(x, z):
					moved += 1
				z += 10.0
			x += 10.0
		assert_eq(moved, 0, "seed %d: only the edge changed" % s)
		for id: String in now.get_poi_names():
			assert_eq(now.get_poi(id), before.get_poi(id), "%s stays (seed %d)" % [id, s])


func test_ground_has_no_step_where_the_foot_begins() -> void:
	var env := _make_env(7)
	var inner := env.get_world_size() * 0.5 - env.config.rim_margin
	for i in 100:
		var along := -inner + i * inner * 0.02
		assert_almost_eq(env.get_height(along, inner - 0.05), env.get_height(along, inner + 0.05), 0.2)


## Floods the edge the way a player moves: walking up to 45 degrees, sprint-jumping up ledges and over gaps
## onto anything flat enough to stand on. Nothing may lead to the edge of the map.
func test_nobody_climbs_out() -> void:
	for s in SEEDS:
		var env := _make_env(s)
		var reach := _highest_reach(env)
		gut.p("seed %d: %.0f m into the edge" % [s, reach])
		assert_lt(reach, env.config.rim_margin - 2.0 * env.config.cell_size, "seed %d stays inside" % s)


## Every version, thruster packs and stairs included.
func test_edge_guard_stops_players_but_not_the_giants_sight_ray() -> void:
	var env := _make_env(7, GameEnvironment.LEGACY_TERRAIN_VERSION)
	await wait_physics_frames(3)
	var space := env.get_world_3d().direct_space_state
	var body := (load("res://game/player/player.tscn") as PackedScene).instantiate() as CharacterBody3D
	var mask := body.collision_mask
	body.free()
	for dir: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
		var from := dir * 200.0 + Vector3(13.0, 250.0, 13.0)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + dir * 300.0, mask))
		assert_false(hit.is_empty(), "a flying player is stopped")
		if not hit.is_empty():
			assert_lt((hit["position"] as Vector3).dot(dir), env.get_world_size() * 0.5)
		assert_true(space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + dir * 300.0,
				HorizonGiant.SIGHT_MASK)).is_empty(), "sight is not")


## Old worlds only look different where nobody can stand, so no player or base ends up inside the drawn rock.
func test_old_edge_is_redrawn_only_where_it_is_too_steep() -> void:
	var env := _make_env(1234, GameEnvironment.PLATEAU_TERRAIN_VERSION)
	var builder := TerrainBuilder.new()
	builder._cfg = env.config
	builder.heights = TerrainBuilder.sample_heights(env)
	var drawn := builder._soften_old_edge()
	var n := TerrainBuilder.grid_size(env.config)
	var changed := 0
	var buried := 0
	for j in range(1, n - 1):
		for i in range(1, n - 1):
			var k := j * n + i
			if drawn[k] != builder.heights[k]:
				changed += 1
				if drawn[k] < builder.heights[k] or _can_stand(builder.heights, n, k, env.config.cell_size):
					buried += 1
	assert_gt(changed, 1000, "the needles are filled out")
	assert_eq(buried, 0, "standable ground is drawn where it is")


func test_range_joins_the_edge_and_is_deterministic() -> void:
	for version: int in [GameEnvironment.TERRAIN_VERSION, GameEnvironment.PLATEAU_TERRAIN_VERSION]:
		var env := _make_env(1234, version)
		var heights := TerrainBuilder.sample_heights(env)
		var p: PackedVector3Array = MountainRange.shape(env, heights)[0]
		var width := MountainRange.COLUMNS + 1
		assert_eq(p.size(), width * MountainRange.ROWS)
		assert_true(p == MountainRange.shape(env, heights)[0], "same world, same mountains")
		var half := env.get_world_size() * 0.5
		var worst := 0.0
		var top := 0.0
		var intruders := 0
		for c in width:
			assert_lt(maxf(absf(p[c].x), absf(p[c].z)), half, "starts under the edge")
			worst = maxf(worst, absf(p[c].y - MountainRange.ground(env, heights, p[c].x, p[c].z)))
			for r in range(1, MountainRange.ROWS):
				var v := p[r * width + c]
				top = maxf(top, v.y)
				if maxf(absf(v.x), absf(v.z)) < half - 0.01:
					intruders += 1
		assert_eq(intruders, 0, "the range stays off the map")
		assert_lt(worst, 3.0, "meets the raised edge")
		assert_gt(top, 200.0, "high country behind")
		assert_lt(p[0].distance_to(p[width - 1]), 0.01, "the ring closes")


func test_range_stays_within_budget() -> void:
	var env := _make_env(1234)
	var mountains := MountainRange.new()
	add_child_autofree(mountains)
	mountains.build(env, TerrainBuilder.sample_heights(env), null)
	assert_eq(mountains.get_child_count(), MountainRange.SECTORS)
	assert_lt(mountains.triangles, 50000, "about half of it is ever in view")
	for mi: MeshInstance3D in mountains.get_children():
		assert_eq(mi.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	assert_eq(mountains.find_children("*", "CollisionObject3D", true, false).size(), 0, "a look only")


## Both passes, from the middle of the map: the giant's body stays above everything nearer than it, terrain
## and range, for most of the walk (new worlds and old ones).
func test_horizon_giant_stays_in_view() -> void:
	var cfg := load(HorizonGiant.CONFIG_PATH) as HorizonGiantConfig
	for s in SEEDS:
		for version: int in [GameEnvironment.TERRAIN_VERSION, GameEnvironment.PLATEAU_TERRAIN_VERSION]:
			var env := _make_env(s, version)
			var p: PackedVector3Array = MountainRange.shape(env, TerrainBuilder.sample_heights(env))[0]
			var eye := Vector3(0.0, env.get_height(0.0, 0.0) + 1.7, 0.0)
			var skyline := _skyline(env, p, eye)
			for close: bool in [false, true]:
				var seen := 0
				var total := 0
				for b in 16:
					var walk := GiantPass.create(0.0, close, TAU * b / 16.0, 1)
					for k in range(3, 18):
						var at := walk.position(cfg, env.get_world_size() * 0.5, cfg.duration(close) * k / 20.0)
						var d := at + Vector3.UP * cfg.body_height - eye
						total += 1
						if d.y / Vector2(d.x, d.z).length() > _blocked(skyline, d):
							seen += 1
				var share := float(seen) / total
				gut.p("seed %d version %d close=%s: %.2f" % [s, version, close, share])
				assert_gt(share, 0.85, "seed %d version %d close=%s: body over the skyline" % [s, version, close])


# --- helpers --------------------------------------------------------------------------------------

## Per column: (distance, slope of the line of sight) of the range's rows and of the raised edge.
func _skyline(env: GameEnvironment, p: PackedVector3Array, eye: Vector3) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var width := MountainRange.COLUMNS + 1
	for c in MountainRange.COLUMNS:
		var line := PackedVector2Array()
		for r in MountainRange.ROWS:
			var d := p[r * width + c] - eye
			var flat := Vector2(d.x, d.z).length()
			line.append(Vector2(flat, d.y / flat))
		var foot := Vector2(p[c].x, p[c].z)
		for k in 12:
			var q := foot * (0.86 + 0.012 * k)
			line.append(Vector2(q.length(), (env.get_height(q.x, q.y) - eye.y) / q.length()))
		out.append(line)
	return out


func _blocked(skyline: Array[PackedVector2Array], d: Vector3) -> float:
	var c := posmod(roundi(atan2(d.x, d.z) / TAU * MountainRange.COLUMNS), MountainRange.COLUMNS)
	var flat := Vector2(d.x, d.z).length()
	var best := -INF
	for v in skyline[c]:
		if v.x < flat:
			best = maxf(best, v.y)
	return best


## Metres into the raised edge a player can get.
func _highest_reach(env: GameEnvironment) -> float:
	var cell := env.config.cell_size
	var n := TerrainBuilder.grid_size(env.config)
	var h := TerrainBuilder.sample_heights(env)
	var margin := int(env.config.rim_margin / cell)
	var seen := PackedByteArray()
	seen.resize(n * n)
	var queue := PackedInt32Array()
	# The last ring of playable ground counts as reached.
	for j in range(margin, n - margin):
		for i in range(margin, n - margin):
			if mini(mini(i, j), mini(n - 1 - i, n - 1 - j)) == margin:
				seen[j * n + i] = 1
				queue.append(j * n + i)
	var best := 0
	while not queue.is_empty():
		var at := queue[queue.size() - 1]
		queue.resize(queue.size() - 1)
		@warning_ignore("integer_division")
		var j := at / n
		var i := at % n
		best = maxi(best, margin - mini(mini(i, j), mini(n - 1 - i, n - 1 - j)))
		for dj in range(-LEAP_CELLS, LEAP_CELLS + 1):
			for di in range(-LEAP_CELLS, LEAP_CELLS + 1):
				var x := i + di
				var z := j + dj
				if x < 1 or z < 1 or x > n - 2 or z > n - 2:
					continue
				var k := z * n + x
				if seen[k] == 1 or mini(mini(x, z), mini(n - 1 - x, n - 1 - z)) > margin:
					continue
				var rise := h[k] - h[at]
				var step := absi(di) <= 1 and absi(dj) <= 1 and rise <= WALK_SLOPE * cell * Vector2(di, dj).length()
				if step or (rise <= JUMP_UP and _can_stand(h, n, k, cell)):
					seen[k] = 1
					queue.append(k)
	return best * cell


func _can_stand(h: PackedFloat32Array, n: int, k: int, cell: float) -> bool:
	return Vector2(h[k + 1] - h[k - 1], h[k + n] - h[k - n]).length() / (2.0 * cell) <= WALK_SLOPE
