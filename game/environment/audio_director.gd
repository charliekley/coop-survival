class_name AudioDirector
extends Node
## Local-only ambience: a day loop and a night loop on the Ambient bus, crossfaded when the phase flips,
## plus a storm wind loop whose volume follows the dust storm amount.

const DAY_ID: String = "ambient_day"
const NIGHT_ID: String = "ambient_night"
const STORM_ID: String = "storm_wind"
const FADE_S: float = 4.0
const SILENT_DB: float = -60.0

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


func _ready() -> void:
	var lib := Sfx.get_library()
	_day = _make_player(lib.find(DAY_ID))
	_night = _make_player(lib.find(NIGHT_ID))
	_day_db = lib.find(DAY_ID).volume_db if lib.find(DAY_ID) != null else 0.0
	_night_db = lib.find(NIGHT_ID).volume_db if lib.find(NIGHT_ID) != null else 0.0
	_day.volume_db = SILENT_DB
	_night.volume_db = SILENT_DB
	_day.play()
	_night.play()
	_storm = _make_player(lib.find(STORM_ID))
	_storm.name = "Storm"
	_storm_db = lib.find(STORM_ID).volume_db if lib.find(STORM_ID) != null else 0.0
	_storm.volume_db = SILENT_DB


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


func get_storm_amount() -> float:
	return _storm_amount


func _exit_tree() -> void:
	# Stop the loops before the AudioServer shuts down, or their playbacks are reported as leaked at exit.
	for p: AudioStreamPlayer in [_day, _night, _storm]:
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


func _make_player(def: SoundDef) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = "Day" if def != null and def.id == DAY_ID else "Night"
	p.bus = &"Ambient"
	if def != null and def.stream != null:
		p.stream = Sfx.make_looping(def.stream)
	add_child(p)
	return p
