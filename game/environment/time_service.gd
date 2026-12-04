class_name TimeService
extends WorldService
## Server-owned day/night clock, replicated to clients a few times per second.
## OWNER: agent F (world/environment).
##
## time_of_day: 0..1 where 0 = midnight, 0.25 = sunrise, 0.5 = noon, 0.75 = sunset.

signal phase_changed(is_night: bool)
signal day_changed(day: int)

## Real seconds per full in-game day. Tunable (agent F may move this into a config resource).
@export var day_length_s: float = 1200.0
@export var start_time: float = 0.3

var time_of_day: float = 0.3
var day: int = 1
var paused: bool = false
var _was_night: bool = false
var _sync_accum: float = 0.0


func get_save_key() -> String:
	return "time"


func serialize() -> Dictionary:
	return {"time_of_day": time_of_day, "day": day}


func deserialize(data: Dictionary) -> void:
	time_of_day = float(data.get("time_of_day", start_time))
	day = int(data.get("day", 1))


func on_world_configured() -> void:
	if is_server() and day == 1 and time_of_day == 0.3:
		time_of_day = start_time
	_apply()


func on_peer_ready(info: PlayerInfo) -> void:
	if info.peer_id != multiplayer.get_unique_id():
		_rpc_sync.rpc_id(info.peer_id, time_of_day, day)


func _process(delta: float) -> void:
	if world == null or not world.is_configured():
		return
	if is_server() and not paused:
		var t := time_of_day + delta / maxf(1.0, day_length_s)
		if t >= 1.0:
			t -= 1.0
			day += 1
			day_changed.emit(day)
		time_of_day = t
		_sync_accum += delta
		if _sync_accum >= 1.0:
			_sync_accum = 0.0
			_rpc_sync.rpc(time_of_day, day)
	elif not is_server():
		time_of_day = fposmod(time_of_day + delta / maxf(1.0, day_length_s), 1.0)
	_apply()


func _apply() -> void:
	world.environment.set_time_of_day(time_of_day)
	var night := is_night()
	if night != _was_night:
		_was_night = night
		phase_changed.emit(night)


func is_night() -> bool:
	return time_of_day < 0.23 or time_of_day > 0.77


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
	_rpc_sync.rpc(time_of_day, day)
	_apply()


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync(t: float, d: int) -> void:
	time_of_day = t
	day = d
