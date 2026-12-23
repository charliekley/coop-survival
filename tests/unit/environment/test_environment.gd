extends GutTest
## GameEnvironment contract: deterministic heights, flat build area, POIs, pod air, collision, build time.

const ENV_SCENE: String = "res://game/environment/environment.tscn"
const REQUIRED_POIS: Array[String] = ["crash_site", "pod", "grove", "ore_field", "cave", "artifact", "aft_section"]
const BUILD_BUDGET_MS: int = 2000
const BUILD_AREA_RADIUS: float = 25.0


func _make_env(world_seed: int) -> GameEnvironment:
	var env := (load(ENV_SCENE) as PackedScene).instantiate() as GameEnvironment
	add_child_autofree(env)
	env.build(world_seed)
	return env


func test_heights_are_deterministic_per_seed() -> void:
	var a := _make_env(4242)
	var b := _make_env(4242)
	var c := _make_env(99)
	var differs := false
	for i in 40:
		var x := -300.0 + 15.0 * i
		var z := 250.0 - 13.0 * i
		assert_eq(a.get_height(x, z), b.get_height(x, z), "same seed -> same height")
		if not is_equal_approx(a.get_height(x, z), c.get_height(x, z)):
			differs = true
	assert_true(differs, "different seed -> different terrain")


func test_crash_area_is_flat() -> void:
	var env := _make_env(7)
	var crash := env.get_poi("crash_site")
	for i in 36:
		for r in [0.0, 8.0, 16.0, BUILD_AREA_RADIUS]:
			var ang := TAU * i / 36.0
			var x: float = crash.x + cos(ang) * r
			var z: float = crash.z + sin(ang) * r
			# The escape pod's crash crater and skid furrow are the one dent in the build area.
			var h := env.get_height(x, z) - env.get_pod_crater(x, z)
			assert_almost_eq(h, crash.y, 0.01, "flat at r=%s" % r)


func test_pois_exist_inside_world_and_pod_near_crash() -> void:
	var env := _make_env(31337)
	var half := env.get_world_size() * 0.5
	var names := env.get_poi_names()
	for n: String in REQUIRED_POIS:
		assert_true(names.has(n), "poi %s exists" % n)
		var p := env.get_poi(n)
		assert_lt(absf(p.x), half, "%s x inside" % n)
		assert_lt(absf(p.z), half, "%s z inside" % n)
		assert_almost_eq(p.y, env.get_height(p.x, p.z), 0.001, "%s sits on terrain" % n)
	assert_lt(env.get_poi("pod").distance_to(env.get_poi("crash_site")), 15.0, "pod near crash site")
	assert_eq(env.get_poi("nonsense"), env.get_poi("crash_site"), "unknown poi -> crash site")


func test_spawn_is_near_pod_and_above_ground() -> void:
	var env := _make_env(5)
	var s := env.get_spawn_point()
	assert_lt(s.distance_to(env.get_poi("pod")), env.config.pod_air_radius, "spawn inside the pod air zone")
	assert_gt(s.y, env.get_height(s.x, s.z), "spawn above ground")


func test_pod_lies_tilted_in_its_crash_crater() -> void:
	var env := _make_env(5)
	var cfg := env.config
	var pod := env.get_poi("pod")
	var xf := env.get_pod_transform()
	assert_almost_eq(rad_to_deg(xf.basis.y.angle_to(Vector3.UP)), cfg.pod_tilt_deg, 0.01, "pod rolled over")
	assert_almost_eq(xf.basis.z.y, 0.0, 0.001, "hatch axis stays level")
	assert_lt(env.get_pod_crater(pod.x, pod.z), 0.0, "pod sits in a crater")
	# The skid furrow runs out behind the pod's high side, the soil berm is piled up ahead of it.
	var furrow := pod + Vector3(xf.basis.x.x, 0.0, xf.basis.x.z).normalized() * cfg.pod_furrow_length * 0.4
	assert_lt(env.get_pod_crater(furrow.x, furrow.z), 0.0, "furrow dug into the ground")
	var bow := pod - Vector3(xf.basis.x.x, 0.0, xf.basis.x.z).normalized() * cfg.pod_bow_berm.y
	assert_gt(env.get_pod_crater(bow.x, bow.z), 0.0, "berm piled up ahead")
	var far := pod + Vector3(0.0, 0.0, 80.0)
	assert_eq(env.get_pod_crater(far.x, far.z), 0.0, "no crater far away")
	# The cabin floor stays above the ground everywhere inside the pod.
	for i in 16:
		var a := TAU * i / 16.0
		for r: float in [0.5, 1.5, cfg.pod_inner_radius]:
			var p := xf * Vector3(cos(a) * r, 0.0, sin(a) * r)
			assert_gt(p.y, env.get_height(p.x, p.z), "floor above ground (%d, %.1f)" % [i, r])


func test_pod_air_zone() -> void:
	var env := _make_env(11)
	var pod := env.get_poi("pod")
	assert_true(env.is_in_pod_air(pod), "at pod")
	assert_true(env.is_in_pod_air(pod + Vector3(3, 0, 0)), "3 m away")
	assert_false(env.is_in_pod_air(pod + Vector3(30, 0, 0)), "30 m away")


func test_poi_layouts_vary_with_seed() -> void:
	var a := _make_env(1)
	var b := _make_env(2)
	assert_ne(a.get_poi("cave"), b.get_poi("cave"), "cave moves with the seed")
	assert_eq(a.get_poi("crash_site").x, 0.0, "crash site is always at the origin")


func test_builds_headless_quickly() -> void:
	var env := (load(ENV_SCENE) as PackedScene).instantiate() as GameEnvironment
	add_child_autofree(env)
	var t0 := Time.get_ticks_msec()
	env.build(1234)
	var ms := Time.get_ticks_msec() - t0
	assert_lt(ms, BUILD_BUDGET_MS, "environment build took %d ms" % ms)
	assert_eq(env.get_node("Generated/TerrainBody").get_child_count(), 1, "terrain collision built")


func test_built_signal_and_rebuild() -> void:
	var env := (load(ENV_SCENE) as PackedScene).instantiate() as GameEnvironment
	add_child_autofree(env)
	watch_signals(env)
	env.build(1)
	env.build(2)
	assert_signal_emit_count(env, "built", 2)
	assert_eq(env.world_seed, 2)


func test_collision_on_layer_one() -> void:
	var env := _make_env(2024)
	await wait_physics_frames(3)
	var space := env.get_world_3d().direct_space_state
	var crash := env.get_poi("crash_site")
	var points: Array[Vector3] = [crash, env.get_poi("grove"), env.get_poi("ore_field"), Vector3(100, 0, -50)]
	for p in points:
		var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, 200.0, p.z), Vector3(p.x, -100.0, p.z), 1)
		var hit := space.intersect_ray(q)
		assert_false(hit.is_empty(), "terrain hit at %s" % p)
		if not hit.is_empty():
			assert_almost_eq((hit["position"] as Vector3).y, env.get_height(p.x, p.z), 0.6, "ray hits terrain surface")
	# Cave dome: a ray from far above the cave roof hits rock well above the ground.
	var cave := env.get_poi("cave")
	var q2 := PhysicsRayQueryParameters3D.create(cave + Vector3(0, 60, 0), cave + Vector3(0, -20, 0), 1)
	var hit2 := space.intersect_ray(q2)
	assert_false(hit2.is_empty(), "cave roof collides")
	if not hit2.is_empty():
		assert_gt((hit2["position"] as Vector3).y, cave.y + 2.0, "roof above the floor")


func test_decor_keeps_build_area_clear() -> void:
	var env := _make_env(8)
	assert_false(env.is_clear_for_decor(0.0, 0.0), "crash site excluded")
	assert_false(env.is_clear_for_decor(BUILD_AREA_RADIUS, 0.0), "build area excluded")
	var art := env.get_poi("artifact")
	assert_false(env.is_clear_for_decor(art.x, art.z), "artifact center excluded")


func test_biomes_anchor_at_home_pois_and_are_deterministic() -> void:
	var env := _make_env(1234)
	assert_eq(env.get_biome_id(0.0, 0.0), "meadow", "crash site is always meadow")
	for pair: Array in [["grove", "grove"], ["ore_field", "badlands"], ["cave", "barrens"]]:
		var p := env.get_poi(str(pair[0]))
		assert_eq(env.get_biome_id(p.x, p.z), str(pair[1]), "%s sits in its biome" % pair[0])
	var w := env.get_biome_weights(37.0, -91.0)
	assert_almost_eq(w.x + w.y + w.z + w.w, 1.0, 0.001, "weights sum to 1")
	var other := _make_env(1234)
	for i in 20:
		var x := -250.0 + i * 25.0
		assert_eq(env.get_biome(x, x * 0.7), other.get_biome(x, x * 0.7), "same seed, same biomes")
	var counts := [0, 0, 0, 0]
	for j in 24:
		for i in 24:
			counts[env.get_biome(-280.0 + i * 24.0, -280.0 + j * 24.0)] += 1
	for c: int in counts:
		assert_gt(c, 40, "every biome covers a real share of the map")
