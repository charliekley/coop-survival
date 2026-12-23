class_name WeatherView
extends Node
## Client-only look and sound of the weather around the camera: eases fog, light, wind, drifting motes,
## blown dust, light shafts, wet ground and loops toward the local mix of biome air, biome weather
## (BiomeWeather) and planet-wide dust storms, so crossing a border or a turn in the weather never pops.
##
## Cheap on purpose: one biome sample every `sample_interval_s`, one batch of environment values every
## `apply_interval_s`, no render passes, no nodes of its own and no writes to the sky material.

## Channels of the eased state.
enum { R, G, B, TINT, DENSITY, OVERCAST, SUN, AMBIENT, WIND, DUST, SHAFTS, COUNT }

const EPS: float = 0.0005
const FULL_TINT: float = 0.92
## A camera jump longer than this (teleport, respawn) snaps instead of easing.
const SNAP_DISTANCE: float = 60.0
## The planet-wide storm eases at most this much per second (its phases jump).
const STORM_RATE: float = 0.12
## Seconds for rain to soak the ground, and for it to dry.
const SOAK_S: float = 25.0
const DRY_S: float = 70.0

var config: WeatherConfig
var _env: GameEnvironment
var _world: World
var _sky: SkyDirector
var _mats: EnvMaterials
var _drift: AmbientDrift
var _audio: AudioDirector
var _now := PackedFloat32Array()
var _goal := PackedFloat32Array()
var _shown := PackedFloat32Array()
var _sample_in: float = 0.0
var _apply_in: float = 0.0
var _elapsed: float = 0.0
var _last := Vector3.INF
var _storm: float = 0.0
var _storm_goal: float = 0.0
var _storm_color: Color = Color.WHITE
var _storm_density: float = 0.0
var _started: bool = false
var _wet: float = 0.0
var _wet_goal: float = 0.0
var _wet_shown: float = -1.0
## Linear gains per WeatherSpec (biomes, then the cave), eased like the look.
var _gain := PackedFloat32Array([0, 0, 0, 0, 0])
var _gain_goal := PackedFloat32Array([0, 0, 0, 0, 0])


func setup(env: GameEnvironment, sky: SkyDirector, mats: EnvMaterials, drift: AmbientDrift, audio: AudioDirector) -> void:
	_env = env
	_world = World.of(env)
	_sky = sky
	_mats = mats
	_drift = drift
	_audio = audio
	_now.resize(COUNT)
	_goal.resize(COUNT)
	_shown.resize(COUNT)
	_now[SUN] = 1.0
	_now[AMBIENT] = 1.0


func set_storm(amount: float, color: Color, fog_density: float) -> void:
	_storm_goal = amount
	_storm_color = color
	_storm_density = fog_density


## Eased channel value, for tests and tools.
func get_channel(channel: int) -> float:
	return _now[channel]


func _process(delta: float) -> void:
	if _world == null or _world.time_service == null or _world.time_service.weather == null:
		return
	config = _world.time_service.weather.config
	var cam := get_viewport().get_camera_3d()
	if cam == null or config == null:
		return
	var p := cam.global_position
	_sample_in -= delta
	var jumped := not _started or p.distance_squared_to(_last) > SNAP_DISTANCE * SNAP_DISTANCE
	if _sample_in <= 0.0 or jumped:
		_sample_in = config.sample_interval_s
		_last = p
		_sample(p)
	if jumped:
		snap()
		return
	_elapsed += delta
	_apply_in -= delta
	if _apply_in > 0.0:
		return
	_apply_in = config.apply_interval_s
	_ease(_elapsed)
	_elapsed = 0.0
	_push(false)


## Jumps straight to the look of the current spot.
func snap() -> void:
	_started = true
	for i in COUNT:
		_now[i] = _goal[i]
	for i in _gain.size():
		_gain[i] = _gain_goal[i]
	_storm = _storm_goal
	_push(true)


func _ease(dt: float) -> void:
	var k := 1.0 - exp(-dt / maxf(config.follow_s, 0.01))
	for i in COUNT:
		_now[i] += (_goal[i] - _now[i]) * k
	for i in _gain.size():
		_gain[i] += (_gain_goal[i] - _gain[i]) * k
	_storm = move_toward(_storm, _storm_goal, STORM_RATE * dt)
	_wet = move_toward(_wet, _wet_goal, dt / (SOAK_S if _wet_goal > _wet else DRY_S))


## Mixes the four biomes' air and weather by the soft border weights at `p`, then the cave's over it.
func _sample(p: Vector3) -> void:
	var blend := _env.get_biome_blend(p.x, p.z)
	var amounts := _world.time_service.weather.amounts()
	var sheltered := _world.is_sheltered(p)
	_env.set_dust_indoors(sheltered)
	for i in COUNT:
		_goal[i] = 0.0
	var tint_sum := 0.0
	var best := 0
	for i in BiomeWeather.BIOMES:
		var s := config.biomes[i]
		var a := amounts[i]
		var w := blend[i]
		if w > blend[best]:
			best = i
		var tint := lerpf(s.air_tint, FULL_TINT, a)
		var c := s.air_color.lerp(s.fog_color, a)
		_goal[R] += c.r * tint * w
		_goal[G] += c.g * tint * w
		_goal[B] += c.b * tint * w
		tint_sum += tint * w
		_goal[DENSITY] += lerpf(s.air_density, s.fog_density, a) * w
		_goal[OVERCAST] += s.overcast * a * w
		_goal[SUN] += lerpf(1.0, s.sun_mult, a) * w
		_goal[AMBIENT] += lerpf(1.0, s.ambient_mult, a) * w
		_goal[WIND] += s.wind * a * w
		_goal[DUST] += s.blown_dust * a * w
		_goal[SHAFTS] += s.shafts * sin(a * PI * 0.5) * w
		_gain_goal[i] = s.sound_gain * a * w * (config.sheltered_gain if sheltered else 1.0)
	if tint_sum > EPS:
		for ch: int in [R, G, B]:
			_goal[ch] /= tint_sum
	_goal[TINT] = tint_sum
	_wet_goal = amounts[BiomeMap.Biome.MEADOW]
	var depth := _env.cave_depth(p.x, p.z)
	var cave := smoothstep(-config.cave_blend, 0.0, depth) if config.cave != null else 0.0
	if cave > 0.0:
		_blend_cave(cave)
	_gain_goal[4] = cave * (config.cave.sound_gain if config.cave != null else 0.0)
	_choose_motes(best, amounts[best] * blend[best], cave, sheltered, p)


func _blend_cave(k: float) -> void:
	var s := config.cave
	_goal[R] = lerpf(_goal[R], s.fog_color.r, k)
	_goal[G] = lerpf(_goal[G], s.fog_color.g, k)
	_goal[B] = lerpf(_goal[B], s.fog_color.b, k)
	_goal[TINT] = lerpf(_goal[TINT], FULL_TINT, k)
	_goal[DENSITY] = lerpf(_goal[DENSITY], s.fog_density, k)
	_goal[OVERCAST] = lerpf(_goal[OVERCAST], s.overcast, k)
	_goal[SUN] = lerpf(_goal[SUN], s.sun_mult, k)
	_goal[AMBIENT] = lerpf(_goal[AMBIENT], s.ambient_mult, k)
	for ch: int in [WIND, DUST, SHAFTS]:
		_goal[ch] *= 1.0 - k
	for i in BiomeWeather.BIOMES:
		_gain_goal[i] *= lerpf(1.0, config.sheltered_gain, k)


func _choose_motes(biome: int, amount: float, cave: float, sheltered: bool, p: Vector3) -> void:
	if _drift == null:
		return
	var spec := config.biomes[biome]
	var share := lerpf(spec.calm_motes, spec.spell_motes, amount)
	var kind: int = spec.motes
	if cave > 0.5:
		kind = config.cave.motes
		share = config.cave.spell_motes
	elif _env.is_near_vent(p, AmbientDrift.VENT_RANGE):
		kind = WeatherSpec.Motes.ASH
		share = maxf(share, 0.6)
	_drift.want(kind, 0.0 if sheltered else share)


func _push(force: bool) -> void:
	var changed := force
	for i in COUNT:
		if absf(_now[i] - _shown[i]) > EPS:
			changed = true
			break
	if changed:
		for i in COUNT:
			_shown[i] = _now[i]
		_sky.set_air(Color(_now[R], _now[G], _now[B]), config.night_fog, _now[TINT], _now[DENSITY],
				_now[OVERCAST], _now[SUN], _now[AMBIENT])
	_sky.set_storm(_storm, _storm_color, _storm_density)
	_mats.set_wind_storm(maxf(_storm, _now[WIND]))
	_env.set_dust(maxf(_storm, _now[DUST]) if maxf(_storm, _now[DUST]) > 0.01 else 0.0)
	_drift.shafts = _now[SHAFTS] * (1.0 - _storm)
	if absf(_wet - _wet_shown) > 0.01:
		_wet_shown = _wet
		_mats.terrain.set_shader_parameter("wetness", _wet)
	if _audio != null:
		_audio.set_storm(_storm)
		for i in _gain.size():
			var spec := config.biomes[i] if i < BiomeWeather.BIOMES else config.cave
			if spec != null:
				_audio.set_weather_loop(spec.sound_id, _gain[i])
