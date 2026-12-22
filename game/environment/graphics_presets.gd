class_name GraphicsPresets
extends RefCounted
## Applies Low/Medium/High to a viewport and an Environment. Stateless helper.
##
##   var data := GraphicsPresets.apply(get_viewport(), world_env.environment, "high", render_scale)
##
## `render_scale` is the player's override of the preset's 3D resolution (RENDER_SCALE_AUTO = preset).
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
## Integrated graphics also lost the device in the sky pass on High (owner's Iris Plus, Vulkan TDR):
## a twinkling sky re-renders and re-filters its radiance map every frame. They get the static sky,
## a radiance map no bigger than this (Sky.RADIANCE_SIZE_64) and a volumetric fog grid capped below.
const INTEGRATED_MAX_SKY_RADIANCE: int = 1
const INTEGRATED_MAX_FOG_GRID: int = 48
## And at night (owner's Iris Plus, device lost again once night fell on High): the moon's shadow map,
## grass shadow casting and more than two sun/moon shadow splits all stack on top of the flashlight's.
const INTEGRATED_MAX_SHADOW_SPLITS: int = 2
const SAFE_SHADOW_DISTANCE: float = 28.0
const SAFE_PARTICLE_DENSITY: float = 0.2
## `render_scale` setting value meaning "use the preset's own scale" (Low 75 %, Medium/High 100 %).
const RENDER_SCALE_AUTO: float = 0.0
## Render scales offered in the settings screen (fraction of the window resolution for the 3D world;
## the UI always draws at full resolution). Below 1.0 the image is upscaled with FSR 1.
const RENDER_SCALE_STEPS: PackedFloat32Array = [0.5, 0.6, 0.67, 0.75, 0.85, 1.0]
const RENDER_SCALE_MIN: float = 0.25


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
	safe.sky_twinkle = false
	safe.sky_radiance_size = mini(safe.sky_radiance_size, INTEGRATED_MAX_SKY_RADIANCE)
	safe.volumetric_fog_size = mini(safe.volumetric_fog_size, INTEGRATED_MAX_FOG_GRID)
	safe.volumetric_fog_depth = mini(safe.volumetric_fog_depth, INTEGRATED_MAX_FOG_GRID)
	safe.ssao_half_size = true
	safe.moon_shadows = false
	safe.grass_shadows = false
	safe.local_shadows = false
	safe.shadow_splits = mini(safe.shadow_splits, INTEGRATED_MAX_SHADOW_SPLITS)
	return safe


## Lowest-risk version of the Low preset, used while the "safe_graphics" setting is on (CrashGuard).
static func safe_mode() -> GraphicsPresetData:
	var safe := load_preset("low").duplicate() as GraphicsPresetData
	safe.shadow_splits = 1
	safe.shadow_max_distance = SAFE_SHADOW_DISTANCE
	safe.local_shadows = false
	safe.particle_density = SAFE_PARTICLE_DENSITY
	return safe


## The 3D render scale to use: the player's `render_scale` setting, or the preset's when it is
## RENDER_SCALE_AUTO (<= 0). Clamped to RENDER_SCALE_MIN..1.
static func resolve_render_scale(data: GraphicsPresetData, render_scale: float) -> float:
	var scale := data.scaling_scale if render_scale <= RENDER_SCALE_AUTO else render_scale
	return clampf(scale, RENDER_SCALE_MIN, 1.0)


## Sets the viewport's 3D scaling for `data` and the `render_scale` setting (see resolve_render_scale).
## Native resolution uses no upscaler; below it the preset's FSR 2 is kept on Forward+, else FSR 1.
static func apply_render_scale(viewport: Viewport, data: GraphicsPresetData, render_scale: float) -> void:
	if viewport == null or data == null:
		return
	var scale := resolve_render_scale(data, render_scale)
	var mode := Viewport.SCALING_3D_MODE_FSR
	if scale >= 1.0:
		mode = Viewport.SCALING_3D_MODE_BILINEAR
	elif data.scaling_mode == Viewport.SCALING_3D_MODE_FSR2 \
			and RenderingServer.get_current_rendering_method() == FORWARD_PLUS:
		mode = Viewport.SCALING_3D_MODE_FSR2
	viewport.scaling_3d_mode = mode
	viewport.scaling_3d_scale = scale


## Contact shading, but never on the OpenGL fallback: there it leaves dark specks on edges in thick fog as soon
## as the 3D resolution drops below native.
static func wants_ssao(data: GraphicsPresetData, rendering_method: String) -> bool:
	return data.ssao and rendering_method != CrashGuard.COMPATIBILITY_METHOD


static func apply(viewport: Viewport, environment: Environment, preset: String,
		render_scale: float = RENDER_SCALE_AUTO) -> GraphicsPresetData:
	var data := load_preset(preset)
	if int(Settings.get_value("safe_graphics")) > 0:
		data = safe_mode()
	elif GpuInfo.is_integrated_gpu():
		data = for_adapter(data, RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU)
	var forward_plus := RenderingServer.get_current_rendering_method() == FORWARD_PLUS
	if viewport != null:
		viewport.msaa_3d = data.msaa_3d as Viewport.MSAA
		viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if data.fxaa else Viewport.SCREEN_SPACE_AA_DISABLED
		viewport.use_taa = data.taa and forward_plus
		viewport.positional_shadow_atlas_size = data.positional_shadow_atlas_size
		apply_render_scale(viewport, data, render_scale)
		viewport.mesh_lod_threshold = data.mesh_lod_threshold
	RenderingServer.directional_shadow_atlas_set_size(data.directional_shadow_size, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(data.soft_shadow_quality as RenderingServer.ShadowQuality)
	RenderingServer.positional_soft_shadow_filter_set_quality(data.soft_shadow_quality as RenderingServer.ShadowQuality)
	RenderingServer.environment_set_ssao_quality(data.ssao_quality as RenderingServer.EnvironmentSSAOQuality,
		data.ssao_half_size, SSAO_ADAPTIVE_TARGET, SSAO_BLUR_PASSES, SSAO_FADEOUT.x, SSAO_FADEOUT.y)
	RenderingServer.environment_set_volumetric_fog_volume_size(data.volumetric_fog_size, data.volumetric_fog_depth)
	if environment != null:
		environment.ssao_enabled = wants_ssao(data, RenderingServer.get_current_rendering_method())
		environment.ssil_enabled = data.ssil
		environment.glow_enabled = data.glow
		environment.sdfgi_enabled = data.sdfgi
		environment.sdfgi_cascades = data.sdfgi_cascades
		environment.volumetric_fog_enabled = data.volumetric_fog
		environment.volumetric_fog_length = data.volumetric_fog_length
	return data
