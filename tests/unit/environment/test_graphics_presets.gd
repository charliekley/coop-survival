extends GutTest
## Graphics presets load, differ in the expected direction and apply to a viewport + Environment.


func _apply(preset: String) -> Array:
	var vp := SubViewport.new()
	add_child_autofree(vp)
	var env := Environment.new()
	var data := GraphicsPresets.apply(vp, env, preset)
	return [data, vp, env]


func test_all_presets_apply_without_errors() -> void:
	for id: String in GraphicsPresets.PRESET_IDS:
		var r := _apply(id)
		var data: GraphicsPresetData = r[0]
		assert_eq(data.id, id, "preset %s loads" % id)


func test_low_is_cheaper_than_high() -> void:
	var low: GraphicsPresetData = _apply("low")[0]
	var high: GraphicsPresetData = _apply("high")[0]
	assert_false(low.ssao, "low: no SSAO")
	assert_false(low.sdfgi, "low: no SDFGI")
	assert_true(high.sdfgi, "high: SDFGI")
	assert_lt(low.flora_density, high.flora_density)
	assert_lt(low.particle_density, high.particle_density, "fewer storm particles on Low")
	assert_lt(low.shadow_max_distance, high.shadow_max_distance)
	assert_lt(low.scaling_scale, 1.0, "low upscales")
	assert_false(low.terrain_detail, "low: flat-shaded terrain (no bump mapping, no glints)")
	assert_true(high.terrain_detail)
	assert_false(low.volumetric_fog, "low: no volumetric fog")


func test_environment_flags_follow_preset() -> void:
	var r := _apply("high")
	var env: Environment = r[2]
	assert_true(env.sdfgi_enabled)
	assert_true(env.ssao_enabled)
	var r2 := _apply("low")
	var env2: Environment = r2[2]
	assert_false(env2.sdfgi_enabled)
	assert_false(env2.glow_enabled)
	assert_eq((r2[1] as Viewport).msaa_3d, Viewport.MSAA_DISABLED)


func test_unknown_preset_falls_back_to_medium() -> void:
	var data: GraphicsPresetData = _apply("ultra-mega")[0]
	assert_eq(data.id, "medium")


func test_environment_applies_setting_changes_headless() -> void:
	var env := (load("res://game/environment/environment.tscn") as PackedScene).instantiate() as GameEnvironment
	add_child_autofree(env)
	env.build(3)
	env.apply_graphics_preset("high")
	env.apply_graphics_preset("low")
	env._on_setting_changed("graphics_preset", "medium")
	assert_true(true, "no errors")


func test_integrated_gpus_drop_sdfgi_and_cap_shadows() -> void:
	var high := GraphicsPresets.load_preset("high")
	var safe := GraphicsPresets.for_adapter(high, RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU)
	assert_false(safe.sdfgi, "no SDFGI on integrated graphics")
	assert_lte(safe.directional_shadow_size, GraphicsPresets.INTEGRATED_MAX_SHADOW_SIZE)
	assert_lte(safe.positional_shadow_atlas_size, GraphicsPresets.INTEGRATED_MAX_SHADOW_SIZE)
	assert_eq(safe.volumetric_fog, high.volumetric_fog, "other High features stay")
	assert_false(safe.sky_twinkle, "static sky: no per-frame radiance re-filtering")
	assert_lte(safe.sky_radiance_size, GraphicsPresets.INTEGRATED_MAX_SKY_RADIANCE)
	assert_lte(safe.volumetric_fog_size, GraphicsPresets.INTEGRATED_MAX_FOG_GRID)
	assert_lte(safe.volumetric_fog_depth, GraphicsPresets.INTEGRATED_MAX_FOG_GRID)
	assert_true(safe.ssao_half_size)
	assert_false(safe.moon_shadows, "no moon shadow map on integrated graphics")
	assert_false(safe.grass_shadows)
	assert_lte(safe.shadow_splits, GraphicsPresets.INTEGRATED_MAX_SHADOW_SPLITS)
	assert_true(high.sky_twinkle, "the shared preset resource keeps its twinkle")
	assert_true(high.sdfgi, "the shared preset resource is not modified")
	assert_eq(GraphicsPresets.for_adapter(high, RenderingDevice.DEVICE_TYPE_DISCRETE_GPU), high)


func test_safe_mode_is_lighter_than_low() -> void:
	var low := GraphicsPresets.load_preset("low")
	var safe := GraphicsPresets.safe_mode()
	assert_lt(safe.shadow_splits, low.shadow_splits)
	assert_lt(safe.shadow_max_distance, low.shadow_max_distance)
	assert_false(safe.local_shadows)
	assert_false(safe.volumetric_fog or safe.ssao or safe.sdfgi or safe.sky_twinkle)
	assert_true(low.local_shadows, "the shared preset resource is untouched")


func test_contact_shading_stays_off_on_the_opengl_fallback() -> void:
	var medium := GraphicsPresets.load_preset("medium")
	assert_true(GraphicsPresets.wants_ssao(medium, "forward_plus"))
	assert_false(GraphicsPresets.wants_ssao(medium, CrashGuard.COMPATIBILITY_METHOD))
	assert_false(GraphicsPresets.wants_ssao(GraphicsPresets.load_preset("low"), "forward_plus"))
