class_name SkyDirector
extends Node
## Drives the sun, two moons, the sky shader, ambient light, fog and glow from the time of day.

const UP_THRESHOLD: float = 0.99
const MIN_STEP: float = 0.0002
const FOG_ALBEDO_LIFT: float = 0.6
const SUNSET_WIDTH: float = 0.25
const STORM_STEP: float = 0.01
## How far the fog colour moves toward the dust tint at full storm.
const STORM_TINT: float = 0.85
## `horizon_color` mirrors sky.gdshaderinc for a point this high (sine of its elevation).
const HAZE_ELEVATION: float = 0.2
## Share of the fog colour in it even under a clear sky.
const HAZE_FOG: float = 0.45
## Twilight haze scatters light the fog colour lacks: how far it leans to a paler grey, and how bright that is.
const HAZE_PALE: float = 0.3
const HAZE_LIFT: float = 1.2
const HORIZON_DAY: Color = Color(0.93, 0.74, 0.6)
const TOP_DAY: Color = Color(0.09, 0.3, 0.52)
const HORIZON_NIGHT: Color = Color(0.07, 0.07, 0.2)
const TOP_NIGHT: Color = Color(0.012, 0.015, 0.06)
const SUNSET: Color = Color(1.0, 0.38, 0.22)
const SKY_SHADER: String = "res://game/environment/shaders/sky.gdshader"
const SKY_STATIC_SHADER: String = "res://game/environment/shaders/sky_static.gdshader"

var night_amount: float = 0.0
var sun_vector: Vector3 = Vector3.UP
var moon_vector: Vector3 = Vector3.DOWN

## OpenGL builds every material again for each combination of directional lights, freezing the game for
## seconds at dusk and dawn. With this on, the sun node also plays the moon and no light is ever hidden.
var single_light: bool = false

var _cfg: SkyConfig
var _sun: DirectionalLight3D
var _moon: DirectionalLight3D
var _world_env: WorldEnvironment
var _sky_mat: ShaderMaterial
var _last_t: float = -1.0
var _storm: float = 0.0
var _storm_color: Color = Color.WHITE
var _storm_density: float = 0.0
## Local air (set_air): fog colour by day and night, how far the fog leans to it, extra density, how much
## it covers the sky, and the sun / ambient light it lets through.
var _air_day: Color = Color.WHITE
var _air_night: Color = Color.BLACK
var _air_tint: float = 0.0
var _air_density: float = 0.0
var _air_overcast: float = 0.0
var _air_sun: float = 1.0
var _air_ambient: float = 1.0
var _sky: Sky
var _sky_step: float = MIN_STEP
var _last_sky_t: float = -1.0


func setup(config: SkyConfig, sun: DirectionalLight3D, moon: DirectionalLight3D, world_env: WorldEnvironment) -> void:
	_cfg = config
	_sun = sun
	_moon = moon
	_world_env = world_env
	var env := world_env.environment
	if env != null and env.sky != null:
		_sky = env.sky
		_sky_mat = env.sky.sky_material as ShaderMaterial


## Graphics preset: twinkling stars (TIME => per-frame radiance re-filtering) or a static sky whose
## radiance map (`radiance_size`, a Sky.RadianceSize) is only rebuilt every `update_step` of the day.
func set_sky_quality(twinkle: bool, radiance_size: int, update_step: float) -> void:
	_sky_step = maxf(MIN_STEP, update_step)
	if _sky == null or _sky_mat == null:
		return
	var path := SKY_SHADER if twinkle else SKY_STATIC_SHADER
	if _sky_mat.shader == null or _sky_mat.shader.resource_path != path:
		_sky_mat.shader = load(path) as Shader
	_sky.radiance_size = radiance_size as Sky.RadianceSize
	_sky.process_mode = Sky.PROCESS_MODE_AUTOMATIC if twinkle else Sky.PROCESS_MODE_INCREMENTAL
	_last_sky_t = -1.0
	if _last_t >= 0.0:
		apply(_last_t, true)


## Share the terrain's existing seamless mip chain. No TIME dependency for low/medium.
func set_cloud_map(noise_map: Texture2D, detail: bool) -> void:
	if _sky_mat != null:
		_sky_mat.set_shader_parameter("sky_noise", noise_map)
		_sky_mat.set_shader_parameter("sky_detail", detail)


func set_moon_shadows(enabled: bool) -> void:
	if _moon != null:
		_moon.shadow_enabled = enabled


## 1 = orthogonal, 2 or 4 = PSSM splits (each split re-draws the shadow casters).
func set_shadow_splits(splits: int) -> void:
	var mode := DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	if splits <= 1:
		mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	elif splits == 2:
		mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	for light: DirectionalLight3D in [_sun, _moon]:
		if light != null:
			light.directional_shadow_mode = mode


func set_shadow_distance(distance: float) -> void:
	if _sun != null:
		_sun.directional_shadow_max_distance = distance
	if _moon != null:
		_moon.directional_shadow_max_distance = distance


## Dust storm overlay (0..1). Re-applies the current time when it changes noticeably.
func set_storm(amount: float, color: Color, fog_density: float) -> void:
	if absf(amount - _storm) < STORM_STEP and is_equal_approx(fog_density, _storm_density):
		return
	_storm = amount
	_storm_color = color
	_storm_density = fog_density
	_reapply()


## The air around the camera (WeatherView: biome tint and local weather). Only fog, light and grading
## values change; the sky's own uniforms (and so its radiance map) stay on their time-of-day steps.
func set_air(day_color: Color, night_scale: float, tint: float, density: float, overcast: float,
		sun_mult: float, ambient_mult: float) -> void:
	_air_day = day_color
	_air_night = day_color * night_scale
	_air_tint = tint
	_air_density = density
	_air_overcast = overcast
	_air_sun = sun_mult
	_air_ambient = ambient_mult
	_reapply()


func _reapply() -> void:
	if _last_t >= 0.0:
		apply(_last_t, true, false)


## Applies the look of time `t` (0..1). Cheap early-out when time barely moved. `force_sky` also rewrites
## the sky material (re-filtering its radiance map), which weather changes must never do.
func apply(t: float, force: bool = false, force_sky: bool = true) -> void:
	if _cfg == null or _sun == null:
		return
	if not force and absf(t - _last_t) < MIN_STEP:
		return
	_last_t = t
	var angle := (t - 0.25) * TAU
	sun_vector = _orbit(angle, _cfg.sun_tilt_deg, _cfg.sun_azimuth_deg)
	moon_vector = _orbit(angle + PI + _cfg.moon_phase_offset * TAU, _cfg.moon_tilt_deg, _cfg.moon_azimuth_deg)
	var moon2 := _orbit(angle * _cfg.moon2_speed + _cfg.moon2_phase_offset * TAU, _cfg.moon2_tilt_deg, _cfg.moon2_azimuth_deg)
	var elev := sun_vector.y
	var day := smoothstep(_cfg.twilight_range.x, _cfg.twilight_range.y, elev)
	night_amount = 1.0 - day
	var sunset := clampf(1.0 - absf(elev - 0.02) / SUNSET_WIDTH, 0.0, 1.0)

	_aim(_sun, sun_vector)
	var sun_k := smoothstep(-0.03, 0.18, elev)
	_sun.light_energy = _cfg.sun_energy * sun_k * _air_sun
	_sun.visible = sun_k > 0.002
	if _cfg.sun_color != null:
		_sun.light_color = _cfg.sun_color.sample(t)

	_aim(_moon, moon_vector)
	var moon_k := smoothstep(-0.05, 0.25, moon_vector.y) * night_amount
	_moon.light_energy = _cfg.moon_energy * moon_k * _air_sun
	_moon.visible = moon_k > 0.002
	_moon.light_color = _cfg.moon_color
	if single_light:
		_merge_lights()

	var env := _world_env.environment
	if env != null:
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_color = _cfg.ambient_color.sample(t) if _cfg.ambient_color != null else Color(0.5, 0.55, 0.7)
		env.ambient_light_energy = lerpf(_cfg.ambient_energy_night, _cfg.ambient_energy_day, day) * _air_ambient
		var fog := _cfg.fog_color.sample(t) if _cfg.fog_color != null else Color(0.5, 0.45, 0.7)
		fog = fog.lerp(_air_night.lerp(_air_day, day), _air_tint)
		if _storm > 0.0:
			fog = fog.lerp(_storm_color * lerpf(0.35, 1.0, day), _storm * STORM_TINT)
		env.ambient_light_sky_contribution = _cfg.ambient_sky_contribution
		env.fog_light_color = fog
		env.fog_density = lerpf(_cfg.fog_density_night, _cfg.fog_density_day, day) + _storm * _storm_density + _air_density
		# A storm swallows the distance: no sky-coloured aerial perspective, the dust tints everything.
		env.fog_aerial_perspective = _cfg.fog_aerial_perspective * (1.0 - _storm) * (1.0 - _air_tint)
		env.fog_sun_scatter = _cfg.fog_sun_scatter * day * _air_sun
		env.fog_sky_affect = lerpf(maxf(_cfg.fog_sky_affect, _air_overcast), 1.0, _storm)
		env.fog_height = _cfg.fog_height
		env.fog_height_density = lerpf(_cfg.fog_height_density_night, _cfg.fog_height_density_day, day)
		env.volumetric_fog_density = lerpf(_cfg.volumetric_density_night, _cfg.volumetric_density_day, day)
		env.volumetric_fog_albedo = fog.lerp(Color.WHITE, FOG_ALBEDO_LIFT)
		env.volumetric_fog_sky_affect = _cfg.volumetric_sky_affect
		env.volumetric_fog_anisotropy = _cfg.volumetric_anisotropy
		env.glow_intensity = lerpf(_cfg.glow_intensity_night, _cfg.glow_intensity_day, day)
		env.tonemap_exposure = lerpf(_cfg.exposure_night, _cfg.exposure_day, day)
		env.tonemap_agx_contrast = lerpf(_cfg.contrast_night, _cfg.contrast_day, day)
		env.adjustment_enabled = true
		env.adjustment_saturation = lerpf(_cfg.saturation_night, _cfg.saturation_day, day)
	# Every sky uniform change re-filters the radiance cubemap, so the sky follows the clock in steps.
	if _sky_mat != null and ((force and force_sky) or absf(t - _last_sky_t) >= _sky_step or _last_sky_t < 0.0):
		_last_sky_t = t
		_sky_mat.set_shader_parameter("sun_dir", sun_vector)
		_sky_mat.set_shader_parameter("moon_dir", moon_vector)
		_sky_mat.set_shader_parameter("moon2_dir", moon2)
		_sky_mat.set_shader_parameter("day_amount", day)
		_sky_mat.set_shader_parameter("twilight_amount", sunset)


## The brighter of sun and moon, on the sun node. Its strength is their difference, so it passes through
## zero when they trade places and the change of direction is never seen.
func _merge_lights() -> void:
	var difference := _sun.light_energy - _moon.light_energy
	if difference < 0.0:
		_aim(_sun, moon_vector)
		_sun.light_color = _moon.light_color
	_sun.light_energy = absf(difference)
	_sun.visible = true
	_moon.visible = false


## Which directional lights draw at time `t`. Renderers build separate shaders for each combination.
func lighting_key(t: float) -> int:
	apply(t, true)
	return int(_sun.visible) | int(_moon.visible) << 1


## Linear sky colour a little above the horizon toward `dir`, under the current fog. Something huge and far
## away fades into this instead of the fog colour, so it never looks cut out of the sky.
func horizon_color(dir: Vector3) -> Vector3:
	var day := 1.0 - night_amount
	var c := HORIZON_NIGHT.srgb_to_linear().lerp(TOP_NIGHT.srgb_to_linear(), pow(HAZE_ELEVATION, 0.5)).lerp(
		HORIZON_DAY.srgb_to_linear().lerp(TOP_DAY.srgb_to_linear(), pow(HAZE_ELEVATION, 0.32)), day)
	var twilight := clampf(1.0 - absf(sun_vector.y - 0.02) / SUNSET_WIDTH, 0.0, 1.0)
	var flat := Vector3(dir.x, 0.0, dir.z).normalized() * sqrt(1.0 - HAZE_ELEVATION * HAZE_ELEVATION)
	var toward := maxf(0.0, (flat + Vector3.UP * HAZE_ELEVATION).dot(sun_vector))
	c += SUNSET.srgb_to_linear() * (pow(toward, 3.0) * twilight * exp(-HAZE_ELEVATION * 4.0) * 1.2)
	var env := _world_env.environment if _world_env != null else null
	if env != null:
		c = c.lerp(env.fog_light_color.srgb_to_linear(), maxf(HAZE_FOG, env.fog_sky_affect))
	c = c.lerp(Color.WHITE * (c.get_luminance() * HAZE_LIFT), HAZE_PALE * twilight)
	return Vector3(c.r, c.g, c.b)


func _orbit(angle: float, tilt_deg: float, azimuth_deg: float) -> Vector3:
	var v := Vector3(-cos(angle), sin(angle), 0.0)
	return v.rotated(Vector3.RIGHT, deg_to_rad(tilt_deg)).rotated(Vector3.UP, deg_to_rad(azimuth_deg)).normalized()


func _aim(light: DirectionalLight3D, to_body: Vector3) -> void:
	var dir := -to_body
	var up := Vector3.RIGHT if absf(dir.dot(Vector3.UP)) > UP_THRESHOLD else Vector3.UP
	light.transform = Transform3D(Basis.looking_at(dir, up), light.transform.origin)
