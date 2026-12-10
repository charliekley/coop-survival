class_name GraphicsPresets
extends RefCounted
## Applies Low/Medium/High to a viewport and an Environment. Stateless helper.
##
##   var data := GraphicsPresets.apply(get_viewport(), world_env.environment, "high")
##
## GameEnvironment calls this at startup and on `Settings.changed("graphics_preset")`.
## Returns the GraphicsPresetData used (flora/LOD/sky/shadow-split fields are applied by the caller).
## SSAO quality, volumetric fog grid and shadow filtering are global RenderingServer settings.

const PRESET_DIR: String = "res://game/environment/presets/"
const DEFAULT_PRESET: String = "medium"
const PRESET_IDS: PackedStringArray = ["low", "medium", "high"]
const FORWARD_PLUS: String = "forward_plus"
## Engine defaults for the SSAO settings the presets do not change.
const SSAO_ADAPTIVE_TARGET: float = 0.5
const SSAO_BLUR_PASSES: int = 2
const SSAO_FADEOUT: Vector2 = Vector2(50.0, 300.0)
## Integrated graphics share system RAM and can lose the GPU device under SDFGI and 4K shadow maps, so
## on those adapters every preset drops SDFGI and caps shadow atlases (High keeps its other features).
const INTEGRATED_MAX_SHADOW_SIZE: int = 2048


static func load_preset(preset: String) -> GraphicsPresetData:
	var id := preset if PRESET_IDS.has(preset) else DEFAULT_PRESET
	var data := load(PRESET_DIR + id + ".tres") as GraphicsPresetData
	if data == null:
		data = GraphicsPresetData.new()
	return data


## Copy of `data` made safe for `adapter_type` (see INTEGRATED_MAX_SHADOW_SIZE); unchanged otherwise.
static func for_adapter(data: GraphicsPresetData, adapter_type: int) -> GraphicsPresetData:
	if adapter_type != RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU:
		return data
	var safe := data.duplicate() as GraphicsPresetData
	safe.sdfgi = false
	safe.directional_shadow_size = mini(safe.directional_shadow_size, INTEGRATED_MAX_SHADOW_SIZE)
	safe.positional_shadow_atlas_size = mini(safe.positional_shadow_atlas_size, INTEGRATED_MAX_SHADOW_SIZE)
	return safe


static func apply(viewport: Viewport, environment: Environment, preset: String) -> GraphicsPresetData:
	var data := for_adapter(load_preset(preset), RenderingServer.get_video_adapter_type())
	var forward_plus := RenderingServer.get_current_rendering_method() == FORWARD_PLUS
	if viewport != null:
		viewport.msaa_3d = data.msaa_3d as Viewport.MSAA
		viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if data.fxaa else Viewport.SCREEN_SPACE_AA_DISABLED
		viewport.use_taa = data.taa and forward_plus
		viewport.positional_shadow_atlas_size = data.positional_shadow_atlas_size
		var mode := data.scaling_mode
		if data.scaling_scale >= 1.0:
			mode = Viewport.SCALING_3D_MODE_BILINEAR
		elif not forward_plus and mode == Viewport.SCALING_3D_MODE_FSR2:
			mode = Viewport.SCALING_3D_MODE_FSR
		viewport.scaling_3d_mode = mode as Viewport.Scaling3DMode
		viewport.scaling_3d_scale = data.scaling_scale if data.scaling_scale < 1.0 else 1.0
		viewport.mesh_lod_threshold = data.mesh_lod_threshold
	RenderingServer.directional_shadow_atlas_set_size(data.directional_shadow_size, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(data.soft_shadow_quality as RenderingServer.ShadowQuality)
	RenderingServer.positional_soft_shadow_filter_set_quality(data.soft_shadow_quality as RenderingServer.ShadowQuality)
	RenderingServer.environment_set_ssao_quality(data.ssao_quality as RenderingServer.EnvironmentSSAOQuality,
		data.ssao_half_size, SSAO_ADAPTIVE_TARGET, SSAO_BLUR_PASSES, SSAO_FADEOUT.x, SSAO_FADEOUT.y)
	RenderingServer.environment_set_volumetric_fog_volume_size(data.volumetric_fog_size, data.volumetric_fog_depth)
	if environment != null:
		environment.ssao_enabled = data.ssao
		environment.ssil_enabled = data.ssil
		environment.glow_enabled = data.glow
		environment.sdfgi_enabled = data.sdfgi
		environment.sdfgi_cascades = data.sdfgi_cascades
		environment.volumetric_fog_enabled = data.volumetric_fog
		environment.volumetric_fog_length = data.volumetric_fog_length
	return data
