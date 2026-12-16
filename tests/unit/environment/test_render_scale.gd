extends GutTest
## The `render_scale` setting: resolves against the preset, applies to the viewport's 3D scaling
## (FSR 1 below native), is offered by the settings panel and is saved with the settings.

var _old_scale: Variant
var _old_preset: Variant


func before_each() -> void:
	_old_scale = Settings.get_value("render_scale", GraphicsPresets.RENDER_SCALE_AUTO)
	_old_preset = Settings.get_value("graphics_preset")


func after_each() -> void:
	Settings.set_value("render_scale", _old_scale)
	Settings.set_value("graphics_preset", _old_preset)


func test_auto_follows_preset_default() -> void:
	var low := GraphicsPresets.load_preset("low")
	var high := GraphicsPresets.load_preset("high")
	assert_almost_eq(GraphicsPresets.resolve_render_scale(low, GraphicsPresets.RENDER_SCALE_AUTO), 0.75, 0.001,
		"Low renders the world at 75 % by default")
	assert_eq(GraphicsPresets.resolve_render_scale(high, GraphicsPresets.RENDER_SCALE_AUTO), 1.0)
	assert_eq(GraphicsPresets.resolve_render_scale(high, 0.5), 0.5, "an explicit scale overrides the preset")
	assert_eq(GraphicsPresets.resolve_render_scale(high, 0.01), GraphicsPresets.RENDER_SCALE_MIN, "clamped")


func test_apply_sets_viewport_scale_and_fsr() -> void:
	var vp := SubViewport.new()
	add_child_autofree(vp)
	GraphicsPresets.apply(vp, Environment.new(), "medium", 0.6)
	assert_almost_eq(vp.scaling_3d_scale, 0.6, 0.001)
	assert_eq(vp.scaling_3d_mode, Viewport.SCALING_3D_MODE_FSR, "upscaled with FSR 1")
	GraphicsPresets.apply_render_scale(vp, GraphicsPresets.load_preset("low"), 1.0)
	assert_eq(vp.scaling_3d_scale, 1.0)
	assert_eq(vp.scaling_3d_mode, Viewport.SCALING_3D_MODE_BILINEAR, "no upscaler at native resolution")
	GraphicsPresets.apply(vp, Environment.new(), "low")
	assert_almost_eq(vp.scaling_3d_scale, 0.75, 0.001, "Auto on Low")


func test_environment_applies_setting_live() -> void:
	var env := (load("res://game/environment/environment.tscn") as PackedScene).instantiate() as GameEnvironment
	add_child_autofree(env)
	env.graphics = GraphicsPresets.load_preset("medium")  # headless runs never apply a preset themselves
	env._on_setting_changed("render_scale", 0.5)
	assert_almost_eq(env.get_viewport().scaling_3d_scale, 0.5, 0.001)
	env._on_setting_changed("render_scale", GraphicsPresets.RENDER_SCALE_AUTO)
	assert_eq(env.get_viewport().scaling_3d_scale, 1.0, "Auto on Medium = native")


func test_panel_writes_setting_and_it_persists() -> void:
	Settings.set_value("graphics_preset", "low")
	Settings.set_value("render_scale", GraphicsPresets.RENDER_SCALE_AUTO)
	var panel := SettingsPanel.new()
	add_child_autofree(panel)
	var opt := panel.get_render_scale_option()
	assert_eq(opt.selected, 0)
	assert_eq(opt.get_item_text(0), "Auto (75 %)")
	var idx := GraphicsPresets.RENDER_SCALE_STEPS.find(0.5) + 1
	opt.select(idx)
	opt.item_selected.emit(idx)
	assert_almost_eq(float(Settings.get_value("render_scale")), 0.5, 0.001)
	var cfg := ConfigFile.new()
	assert_eq(cfg.load(Settings.profile_dir().path_join("settings.cfg")), OK)
	assert_almost_eq(float(cfg.get_value("settings", "render_scale", -1.0)), 0.5, 0.001, "saved to settings.cfg")
	panel.reload()
	assert_eq(opt.selected, idx, "reload shows the saved value")
