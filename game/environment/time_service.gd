class_name TimeService
extends WorldService
## Server-owned day/night clock. Clients free-run locally and are corrected once per
## `TimeConfig.sync_interval_s` (unreliable); joiners and explicit jumps are sent reliably.
## OWNER: agent F (world/environment).
##
## time_of_day: 0..1 where 0 = midnight, 0.25 = sunrise, 0.5 = noon, 0.75 = sunset.
## Tunables (day length, start time, night thresholds) live in `time_config.tres`.

signal phase_changed(is_night: bool)
signal day_changed(day: int)

const DEFAULT_CONFIG_PATH: String = "res://game/environment/time_config.tres"

@export var config: TimeConfig

var time_of_day: float = 0.3
var day: int = 1
var paused: bool = false
var _was_night: bool = false
var _sync_accum: float = 0.0
var _loaded_from_save: bool = false


func _ready() -> void:
	_ensure_config()
	time_of_day = config.start_time
	_was_night = is_night()


func _ensure_config() -> void:
	if config == null:
		config = load(DEFAULT_CONFIG_PATH) as TimeConfig
	if config == null:
		config = TimeConfig.new()


func get_save_key() -> String:
	return "time"


func serialize() -> Dictionary:
	return {"time_of_day": time_of_day, "day": day}


func deserialize(data: Dictionary) -> void:
	_ensure_config()
	time_of_day = fposmod(float(data.get("time_of_day", config.start_time)), 1.0)
	day = maxi(1, int(data.get("day", 1)))
	_loaded_from_save = true
	_was_night = is_night()


func on_world_configured() -> void:
	_ensure_config()
	if is_server() and not _loaded_from_save:
		time_of_day = config.start_time
	_apply()


func on_peer_ready(info: PlayerInfo) -> void:
	if info.peer_id != multiplayer.get_unique_id():
		# Reliable: a joiner must not miss its first sync.
		_rpc_sync_reliable.rpc_id(info.peer_id, time_of_day, day)


func _process(delta: float) -> void:
	if world == null or not world.is_configured():
		return
	if is_server():
		if not paused:
			advance(delta)
			_sync_accum += delta
			if _sync_accum >= config.sync_interval_s:
				_sync_accum = 0.0
				_rpc_sync.rpc(time_of_day, day)
	else:
		time_of_day = fposmod(time_of_day + delta / maxf(1.0, config.day_length_s), 1.0)
	_apply()


## Advances the clock by `delta` real seconds (wraps the day, emits day/phase signals). Pure logic.
func advance(delta: float) -> void:
	_ensure_config()
	var t := time_of_day + delta / maxf(1.0, config.day_length_s)
	while t >= 1.0:
		t -= 1.0
		day += 1
		day_changed.emit(day)
	time_of_day = t
	_update_phase()


func _apply() -> void:
	if world != null and world.environment != null:
		world.environment.set_time_of_day(time_of_day)
	_update_phase()


func _update_phase() -> void:
	var night := is_night()
	if night != _was_night:
		_was_night = night
		phase_changed.emit(night)


func is_night() -> bool:
	_ensure_config()
	return config.is_night_at(time_of_day)


func get_time_of_day() -> float:
	return time_of_day


## "HH:MM" on a 24h clock.
func get_clock_string() -> String:
	var minutes := int(time_of_day * 24.0 * 60.0)
	return "%02d:%02d" % [minutes / 60, minutes % 60]


## Server/debug: jump to a time.
func set_time(t: float) -> void:
	if not is_server():
		return
	time_of_day = fposmod(t, 1.0)
	_rpc_sync_reliable.rpc(time_of_day, day)
	_apply()


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync(t: float, d: int) -> void:
	time_of_day = t
	day = d


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_reliable(t: float, d: int) -> void:
	time_of_day = t
	day = d
	_update_phase()
