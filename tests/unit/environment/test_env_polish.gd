extends GutTest
## Integrated-GPU presets (sky, shadows, flora LOD), biome ambience weights, the new sounds, neutral
## biome-tinted pebbles and the glow pool's upward-facing water.


func _sky_rig() -> Array:
	var env := Environment.new()
	var sky := Sky.new()
	var mat := ShaderMaterial.new()
	mat.shader = load(SkyDirector.SKY_SHADER) as Shader
	sky.sky_material = mat
	env.sky = sky
	var we := WorldEnvironment.new()
	we.environment = env
	var sun := DirectionalLight3D.new()
	var moon := DirectionalLight3D.new()
	for n: Node in [we, sun, moon]:
		add_child_autofree(n)
	var dir := SkyDirector.new()
	add_child_autofree(dir)
	dir.setup(load("res://game/environment/sky_config.tres") as SkyConfig, sun, moon, we)
	return [dir, sky, mat, sun, moon]


func test_low_and_medium_are_light_on_integrated_gpus() -> void:
	var low := GraphicsPresets.load_preset("low")
	var medium := GraphicsPresets.load_preset("medium")
	var high := GraphicsPresets.load_preset("high")
	assert_ne(low.scaling_mode, Viewport.SCALING_3D_MODE_FSR2, "no FSR2 on Low (motion-vector pass + heavy compute)")
	assert_lt(low.scaling_scale, 1.0, "Low renders below native resolution")
	assert_false(low.flora_shadows, "no flora shadows on Low")
	assert_false(low.sky_twinkle, "static sky on Low")
	assert_false(medium.sky_twinkle, "static sky on Medium")
	assert_true(high.sky_twinkle)
	assert_lt(low.shadow_splits, high.shadow_splits, "fewer shadow cascades on Low")
	assert_lt(medium.shadow_splits, high.shadow_splits, "fewer shadow cascades on Medium")
	assert_gt(low.mesh_lod_threshold, medium.mesh_lod_threshold, "Low switches to coarse LODs sooner")
	assert_gt(medium.mesh_lod_threshold, high.mesh_lod_threshold - 0.001)
	assert_lt(low.sky_radiance_size, high.sky_radiance_size)
	assert_lt(low.terrain_lod_distance, medium.terrain_lod_distance)
	for p: GraphicsPresetData in [low, medium, high]:
		assert_true([1, 2, 4].has(p.shadow_splits), "%s: valid shadow split count" % p.id)


func test_preset_applies_lod_threshold_and_upscaler() -> void:
	var vp := SubViewport.new()
	add_child_autofree(vp)
	GraphicsPresets.apply(vp, Environment.new(), "low")
	assert_eq(vp.mesh_lod_threshold, GraphicsPresets.load_preset("low").mesh_lod_threshold)
	assert_ne(vp.scaling_3d_mode, Viewport.SCALING_3D_MODE_FSR2)
	assert_lt(vp.scaling_3d_scale, 1.0)
	GraphicsPresets.apply(vp, Environment.new(), "high")
	assert_eq(vp.scaling_3d_scale, 1.0)


func test_sky_director_switches_static_sky_and_splits() -> void:
	var rig := _sky_rig()
	var dir: SkyDirector = rig[0]
	var sky: Sky = rig[1]
	var mat: ShaderMaterial = rig[2]
	dir.apply(0.5, true)
	dir.set_sky_quality(false, Sky.RADIANCE_SIZE_32, 0.001)
	assert_eq(mat.shader.resource_path, SkyDirector.SKY_STATIC_SHADER, "no TIME in the sky shader")
	assert_eq(sky.radiance_size, Sky.RADIANCE_SIZE_32)
	assert_eq(sky.process_mode, Sky.PROCESS_MODE_INCREMENTAL)
	assert_false((mat.shader as Shader).code.contains("#define STAR_TWINKLE"), "static variant: no TIME, no per-frame re-filtering")
	dir.set_sky_quality(true, Sky.RADIANCE_SIZE_256, 0.0002)
	assert_eq(mat.shader.resource_path, SkyDirector.SKY_SHADER)
	dir.set_shadow_splits(1)
	assert_eq((rig[3] as DirectionalLight3D).directional_shadow_mode, DirectionalLight3D.SHADOW_ORTHOGONAL)
	dir.set_shadow_splits(2)
	assert_eq((rig[4] as DirectionalLight3D).directional_shadow_mode, DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS)


func test_ambience_crossfades_with_biome_weights() -> void:
	var cfg := load(AudioDirector.AMBIENCE_CONFIG) as AmbienceConfig
	assert_eq(cfg.biome_sounds.size(), BiomeMap.IDS.size(), "one loop per biome")
	var meadow_day := cfg.gains(Vector4(1, 0, 0, 0), 0.0)
	assert_almost_eq(meadow_day.x, cfg.day_gain.x, 0.0001)
	assert_eq(meadow_day.y + meadow_day.z + meadow_day.w, 0.0, "other biomes silent")
	var border := cfg.gains(Vector4(0.5, 0.0, 0.5, 0.0), 0.0)
	assert_almost_eq(border.x, cfg.day_gain.x * 0.5, 0.0001, "half meadow")
	assert_almost_eq(border.z, cfg.day_gain.z * 0.5, 0.0001, "half badlands")
	var grove_night := cfg.gains(Vector4(0, 1, 0, 0), 1.0)
	var grove_day := cfg.gains(Vector4(0, 1, 0, 0), 0.0)
	assert_gt(grove_night.y, grove_day.y, "the grove hums louder at night")
	var lib := Sfx.get_library()
	for id: String in cfg.biome_sounds:
		var def := lib.find(id)
		assert_not_null(def, "ambience %s exists" % id)
		if def != null:
			assert_true(def.loop, "%s loops" % id)
			assert_eq(def.bus, &"Ambient")
	var hb := load("res://game/environment/heartbeat_config.tres") as HeartbeatConfig
	assert_not_null(lib.find(hb.thump_sound_id), "heartbeat thump exists")
	assert_not_null(lib.find(hb.hum_sound_id), "landmark hum exists")


func test_pebbles_are_neutral_stone_tinted_by_biome() -> void:
	var cfg := load("res://game/environment/environment_config.tres") as EnvironmentConfig
	var top := cfg.pebble_color_top
	assert_lt(absf(top.r - top.g), 0.1, "no salmon cast on the pebble stone")
	var tints := cfg.pebble_biome_tints
	assert_eq(tints.size(), 4)
	var bad := FloraScatter.pebble_tint(Vector4(0, 0, 1, 0), tints)
	assert_almost_eq(bad.r, tints[2].r, 0.0001, "pure badlands = badlands tint")
	var mix := FloraScatter.pebble_tint(Vector4(0.5, 0, 0.5, 0), tints)
	assert_almost_eq(mix.g, (tints[0].g + tints[2].g) * 0.5, 0.0001, "blends across borders")


func test_glow_pool_water_faces_up() -> void:
	var disc := LandmarkBuilder.water_disc(5.0, 12)
	assert_eq(disc.indices.size(), 12 * 3)
	for n: Vector3 in disc.normals:
		assert_gt(n.y, 0.99, "water normal points up")


func test_ribbonwings_share_one_small_mesh() -> void:
	var mesh := preload("res://game/environment/verge.gd").wing_mesh()
	assert_eq(mesh.get_surface_count(),1)
	assert_lt(mesh.surface_get_array_len(0),160)
	assert_gt(mesh.get_aabb().size.x,.25)


func test_one_light_plays_sun_and_moon_on_opengl() -> void:
	var parts := _sky_rig()
	var dir: SkyDirector = parts[0]
	var sun: DirectionalLight3D = parts[3]
	var moon: DirectionalLight3D = parts[4]
	dir.single_light = true
	var last := -1.0
	for i in 289:
		var t := i / 288.0
		dir.apply(t, true)
		assert_true(sun.visible and not moon.visible, "same lights all day, so nothing recompiles")
		if last >= 0.0 and absf(sun.light_energy - last) > 0.35:
			fail_test("light jumps at %.3f" % t)
		last = sun.light_energy
	dir.apply(0.0, true)
	assert_gt(sun.global_basis.z.dot(dir.moon_vector), 0.99, "moonlight comes from the moon")
	dir.apply(0.5, true)
	assert_gt(sun.global_basis.z.dot(dir.sun_vector), 0.99)
