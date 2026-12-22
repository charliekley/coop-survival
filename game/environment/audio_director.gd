class_name AudioDirector
extends Node
## Local-only ambience on the Ambient bus: a day loop and a night loop (the bed), crossfaded when the phase
## flips; one loop per biome (AmbienceConfig), crossfaded by the biome weights at the listener and
## scaled by day/night; and a storm wind loop whose volume follows the dust storm amount.

const DAY_ID: String = "ambient_day"
const NIGHT_ID: String = "ambient_night"
const STORM_ID: String = "storm_wind"
const FADE_S: float = 4.0
const SILENT_DB: float = -60.0
## Below this linear gain a biome loop is paused (saves mixing four streams all the time).
const MIN_GAIN: float = 0.002
const AMBIENCE_CONFIG: String = "res://game/environment/ambience_config.tres"

@export var ambience: AmbienceConfig

var _day: AudioStreamPlayer
var _night: AudioStreamPlayer
var _storm: AudioStreamPlayer
var _storm_db: float = 0.0
var _storm_amount: float = 0.0
var _day_db: float = 0.0
var _night_db: float = 0.0
var _is_night: bool = false
var _started: bool = false
var _tween: Tween
var _env: GameEnvironment
## One per biome (BiomeMap order); null where the library has no sound.
var _biome_players: Array[AudioStreamPlayer] = []
var _biome_db: PackedFloat32Array = PackedFloat32Array()
var _gains: Vector4 = Vector4.ZERO
var _target: Vector4 = Vector4.ZERO
var _night_amount: float = 0.0
var _sample_accum: float = 0.0
## Weather loops by sound id: [AudioStreamPlayer, base volume_db]; made the first time they are heard.
var _weather: Dictionary = {}


func _ready() -> void:
	if ambience == null:
		ambience = load(AMBIENCE_CONFIG) as AmbienceConfig
	var lib := Sfx.get_library()
	var bed := linear_to_db(ambience.bed_gain) if ambience != null else 0.0
	_day = _make_player(lib.find(DAY_ID), "Day")
	_night = _make_player(lib.find(NIGHT_ID), "Night")
	_day_db = (lib.find(DAY_ID).volume_db if lib.find(DAY_ID) != null else 0.0) + bed
	_night_db = (lib.find(NIGHT_ID).volume_db if lib.find(NIGHT_ID) != null else 0.0) + bed
	_day.volume_db = SILENT_DB
	_night.volume_db = SILENT_DB
	_day.play()
	_night.play()
	_storm = _make_player(lib.find(STORM_ID), "Storm")
	_storm_db = lib.find(STORM_ID).volume_db if lib.find(STORM_ID) != null else 0.0
	_storm.volume_db = SILENT_DB
	if ambience != null:
		for i in ambience.biome_sounds.size():
			var def := lib.find(ambience.biome_sounds[i])
			var p: AudioStreamPlayer = null
			if def != null and def.stream != null:
				p = _make_player(def, "Biome_" + ambience.biome_sounds[i])
				p.volume_db = SILENT_DB
			_biome_players.append(p)
			_biome_db.append(def.volume_db if def != null else 0.0)


## The environment whose biome weights are sampled at the listener (the active camera).
func setup_world(env: GameEnvironment) -> void:
	_env = env
	_sample_accum = ambience.sample_interval_s if ambience != null else 0.0


## 0 = day .. 1 = full night (SkyDirector.night_amount); scales the biome loops.
func set_night_amount(amount: float) -> void:
	_night_amount = clampf(amount, 0.0, 1.0)


## Current linear gains of the biome loops (meadow, grove, badlands, barrens), for tests/debug.
func get_biome_gains() -> Vector4:
	return _gains


func _process(delta: float) -> void:
	if ambience == null or _env == null or _biome_players.is_empty():
		return
	_sample_accum += delta
	if _sample_accum >= ambience.sample_interval_s:
		_sample_accum = 0.0
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			var p := cam.global_position
			_target = ambience.gains(_env.get_biome_blend(p.x, p.z), _night_amount)
	var k := 1.0 - exp(-delta / maxf(ambience.follow_s, 0.01))
	_gains += (_target - _gains) * k
	for i in mini(_biome_players.size(), 4):
		var player := _biome_players[i]
		if player == null:
			continue
		var g := _gains[i]
		if g < MIN_GAIN:
			if player.playing:
				player.stop()
			continue
		player.volume_db = _biome_db[i] + linear_to_db(g)
		if not player.playing:
			player.play()


## 0..1 dust storm amount; the wind loop plays only while it is above zero.
func set_storm(amount: float) -> void:
	_storm_amount = clampf(amount, 0.0, 1.0)
	if _storm == null or _storm.stream == null:
		return
	if _storm_amount <= 0.0:
		if _storm.playing:
			_storm.stop()
		return
	_storm.volume_db = _storm_db + linear_to_db(_storm_amount)
	if not _storm.playing:
		_storm.play()


## Linear gain of a weather loop (WeatherView); silent loops are stopped.
func set_weather_loop(sound_id: String, gain: float) -> void:
	if sound_id == "":
		return
	if not _weather.has(sound_id):
		if gain < MIN_GAIN:
			return
		var def := Sfx.get_library().find(sound_id)
		_weather[sound_id] = [_make_player(def, "Weather_" + sound_id), def.volume_db if def != null else 0.0]
	var player := _weather[sound_id][0] as AudioStreamPlayer
	if player.stream == null:
		return
	if gain < MIN_GAIN:
		if player.playing:
			player.stop()
		return
	player.volume_db = float(_weather[sound_id][1]) + linear_to_db(gain)
	if not player.playing:
		player.play()


func get_storm_amount() -> float:
	return _storm_amount


func _exit_tree() -> void:
	# Stop the loops before the AudioServer shuts down, or their playbacks are reported as leaked at exit.
	var all: Array[AudioStreamPlayer] = [_day, _night, _storm]
	all.append_array(_biome_players)
	for row: Array in _weather.values():
		all.append(row[0])
	_weather.clear()
	for p: AudioStreamPlayer in all:
		if p != null:
			p.stop()
			p.stream = null


## Call whenever the phase is known (also at startup with `instant`).
func set_night(night: bool, instant: bool = false) -> void:
	if _day == null:
		return
	if _started and night == _is_night and not instant:
		return
	_started = true
	_is_night = night
	var day_target := SILENT_DB if night else _day_db
	var night_target := _night_db if night else SILENT_DB
	if _tween != null:
		_tween.kill()
	if instant:
		_day.volume_db = day_target
		_night.volume_db = night_target
		return
	_tween = create_tween().set_parallel(true)
	_tween.tween_property(_day, "volume_db", day_target, FADE_S)
	_tween.tween_property(_night, "volume_db", night_target, FADE_S)


func _make_player(def: SoundDef, node_name: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = node_name
	p.bus = &"Ambient"
	if def != null and def.stream != null:
		p.stream = Sfx.make_looping(def.stream)
	add_child(p)
	return p
