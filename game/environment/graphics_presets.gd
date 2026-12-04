class_name GraphicsPresets
extends RefCounted
## Applies Low/Medium/High to a viewport and an Environment. Stateless helper.
##
##   var data := GraphicsPresets.apply(get_viewport(), world_env.environment, "high")
##
## GameEnvironment calls this at startup and on `Settings.changed("graphics_preset")`.
## Returns the GraphicsPresetData used (flora/LOD fields are applied by the caller).

const PRESET_DIR: String = "res://game/environment/presets/"
const DEFAULT_PRESET: String = "medium"
const PRESET_IDS: PackedStringArray = ["low", "medium", "high"]
const FORWARD_PLUS: String = "forward_plus"


static func load_preset(preset: String) -> GraphicsPresetData:
	var id := preset if PRESET_IDS.has(preset) else DEFAULT_PRESET
	var data := load(PRESET_DIR + id + ".tres") as GraphicsPresetData
	if data == null:
		data = GraphicsPresetData.new()
	return data


static func apply(viewport: Viewport, environment: Environment, preset: String) -> GraphicsPresetData:
	var data := load_preset(preset)
	var forward_plus := RenderingServer.get_current_rendering_method() == FORWARD_PLUS
	if viewport != null:
		viewport.msaa_3d = data.msaa_3d as Viewport.MSAA
		viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if data.fxaa else Viewport.SCREEN_SPACE_AA_DISABLED
		viewport.use_taa = data.taa and forward_plus
		viewport.positional_shadow_atlas_size = data.positional_shadow_atlas_size
		var mode := data.scaling_mode
		if data.scaling_scale >= 1.0:
			mode = Viewport.SCALING_3D_MODE_BILINEAR
		elif not forward_plus:
			mode = Viewport.SCALING_3D_MODE_BILINEAR
		viewport.scaling_3d_mode = mode as Viewport.Scaling3DMode
		viewport.scaling_3d_scale = data.scaling_scale if data.scaling_scale < 1.0 else 1.0
	RenderingServer.directional_shadow_atlas_set_size(data.directional_shadow_size, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(data.soft_shadow_quality as RenderingServer.ShadowQuality)
	RenderingServer.positional_soft_shadow_filter_set_quality(data.soft_shadow_quality as RenderingServer.ShadowQuality)
	if environment != null:
		environment.ssao_enabled = data.ssao
		environment.ssil_enabled = data.ssil
		environment.glow_enabled = data.glow
		environment.sdfgi_enabled = data.sdfgi
		environment.sdfgi_cascades = data.sdfgi_cascades
		environment.volumetric_fog_enabled = data.volumetric_fog
		environment.volumetric_fog_length = data.volumetric_fog_length
	return data
