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
## Everyone: night falls in about `config.dusk_warning_s` seconds.
signal dusk_warning
## Everyone (host + clients): how many players are asleep and how many are needed to skip the night.
signal sleep_changed(sleeping: int, needed: int)
## Everyone: the dust storm phase changed (StormCycle.Phase).
signal storm_changed(phase: int)

const DEFAULT_CONFIG_PATH: String = "res://game/environment/time_config.tres"
const STORM_SEED_SALT: int = 977

@export var config: TimeConfig

var time_of_day: float = 0.3
var day: int = 1
var paused: bool = false
var _was_night: bool = false
var _was_dusk: bool = false
var _sync_accum: float = 0.0
var _loaded_from_save: bool = false
## Server: player_key -> cot entity_id. Clients only see the counts (sleep_changed).
var sleepers: Dictionary = {}
var sleeping_count: int = 0
var sleep_needed: int = 0
## Dust storms (server-driven, replicated on phase change; saved under "storm").
var storm := StormCycle.new()
## Each biome's own weather (child node "Weather"; saved under "weather" in this service's data).
var weather: BiomeWeather
## Emergent worn trails (child node "GroundWear"; saved under "wear" in this service's data).
var wear: GroundWear


func _ready() -> void:
	_ensure_config()
	# Built in code (same name on every peer, so its RPC path matches) to keep world.tscn untouched.
	wear = GroundWear.new()
	wear.name = "GroundWear"
	add_child(wear)
	weather = BiomeWeather.new()
	weather.name = "Weather"
	add_child(weather)
	time_of_day = config.start_time
	_was_night = is_night()
	_was_dusk = is_dusk()


func _ensure_config() -> void:
	if config == null:
		config = load(DEFAULT_CONFIG_PATH) as TimeConfig
	if config == null:
		config = TimeConfig.new()


func get_save_key() -> String:
	return "time"


func serialize() -> Dictionary:
	return {"time_of_day": time_of_day, "day": day, "wear": wear.serialize(),
		"weather": weather.serialize(), "storm": [storm.phase, storm.time_left]}


func deserialize(data: Dictionary) -> void:
	_ensure_config()
	time_of_day = fposmod(float(data.get("time_of_day", config.start_time)), 1.0)
	day = maxi(1, int(data.get("day", 1)))
	_loaded_from_save = true
	wear.deserialize(data.get("wear", {}))
	weather.deserialize(data.get("weather"))
	_restore_storm(data.get("storm"))
	_was_night = is_night()
	_was_dusk = is_dusk()


## Picks a saved storm (or the calm before one) up where it was. Older saves have none: clear skies.
func _restore_storm(saved: Variant) -> void:
	if storm.config == null or not saved is Array or (saved as Array).size() != 2:
		return
	var phase := int(saved[0])
	var left := float(saved[1])
	if phase >= StormCycle.Phase.CLEAR and phase <= StormCycle.Phase.STORM and is_finite(left):
		storm.enter(phase, clampf(left, 0.0, config.storm_clear_max_s))


func on_world_configured() -> void:
	_ensure_config()
	storm.setup(config, int(world.info.get("seed", 0)) + STORM_SEED_SALT)
	weather.setup(self, int(world.info.get("seed", 0)))
	wear.setup(world)
	if is_server() and not _loaded_from_save:
		time_of_day = config.start_time
	_apply()


func on_peer_ready(info: PlayerInfo) -> void:
	if info.peer_id != multiplayer.get_unique_id():
		# Reliable: a joiner must not miss its first sync.
		_rpc_sync_reliable.rpc_id(info.peer_id, time_of_day, day)
		_rpc_storm.rpc_id(info.peer_id, storm.phase, storm.time_left)
		weather.send_snapshot(info.peer_id)
		wear.send_snapshot(info.peer_id)


func _process(delta: float) -> void:
	if world == null or not world.is_configured():
		return
	if is_server() and not sleepers.is_empty():
		_validate_sleepers()
	_advance_storm(delta)
	if is_server():
		if not paused:
			advance(delta)
			_sync_accum += delta
			if _sync_accum >= config.sync_interval_s:
				_sync_accum = 0.0
				_rpc_sync.rpc(time_of_day, day)
	else:
		# Predict the day rollover too (the next sync confirms it), so the world clock never jumps back.
		var t := time_of_day + delta / maxf(1.0, config.day_length_s)
		if t >= 1.0:
			t -= 1.0
			day += 1
		time_of_day = t
	_apply()


func _advance_storm(delta: float) -> void:
	if storm.config == null:
		return
	var auto := is_server() and config.storms_enabled
	if storm.advance(delta, auto):
		_rpc_storm.rpc(storm.phase, storm.time_left)
		storm_changed.emit(storm.phase)
	weather.advance(delta, auto)
	if world.environment != null:
		world.environment.set_storm(storm.intensity(), config.storm_fog_color, config.storm_fog_density)


## Server: jump straight to a storm phase (tests, debug). Replicates like a natural change.
func server_set_storm(phase: int, seconds: float = -1.0) -> void:
	if not is_server():
		return
	storm.enter(phase, seconds)
	_rpc_storm.rpc(storm.phase, storm.time_left)
	storm_changed.emit(storm.phase)


@rpc("authority", "call_remote", "reliable")
func _rpc_storm(phase: int, seconds: float) -> void:
	var changed := phase != storm.phase
	storm.enter(phase, seconds)
	if changed:
		storm_changed.emit(phase)


func is_storm() -> bool:
	return storm.is_storm()


## Oxygen drain multiplier for someone outside breathable air right now.
func get_o2_drain_mult() -> float:
	return config.storm_o2_drain_mult if storm.is_storm() else 1.0


## Solar output multiplier: falls to `storm_solar_mult` as the dust thickens (warning ramps down).
## With `pos`, the local weather there counts too (drizzle, spore fog...).
func get_solar_mult(pos: Vector3 = Vector3.INF) -> float:
	var mult := lerpf(1.0, config.storm_solar_mult, storm.intensity())
	return mult * weather.solar_at(pos) if weather != null and pos.is_finite() else mult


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
		world.environment.set_world_clock(get_world_seconds())
	_update_phase()


## Continuous world clock in seconds (day 1 midnight = 0), derived from the replicated day + time of day,
## so every peer agrees on it without an extra RPC. Drives the planet's heartbeat.
func get_world_seconds() -> float:
	_ensure_config()
	return (float(day - 1) + time_of_day) * config.day_length_s


func _update_phase() -> void:
	var dusk := is_dusk()
	if dusk and not _was_dusk:
		dusk_warning.emit()
	_was_dusk = dusk
	var night := is_night()
	if night != _was_night:
		_was_night = night
		phase_changed.emit(night)


func is_night() -> bool:
	_ensure_config()
	return config.is_night_at(time_of_day)


## The last `config.dusk_warning_s` seconds of daylight.
func is_dusk() -> bool:
	_ensure_config()
	var window := config.dusk_warning_s / maxf(1.0, config.day_length_s)
	return time_of_day <= config.night_start and time_of_day > config.night_start - window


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


# --- Sleeping ----------------------------------------------------------------------------------------

## Client: lie down in cot `entity_id` (server checks it's night, the cot exists and you're next to it).
func request_sleep(entity_id: int) -> void:
	_srv_sleep.rpc_id(1, entity_id)


@rpc("any_peer", "call_local", "reliable")
func _srv_sleep(entity_id: int) -> void:
	if not is_server():
		return
	var key := sender_key()
	if key == "" or not is_night() or not _can_sleep(key, entity_id):
		return
	sleepers[key] = entity_id
	_check_sleep()


func _can_sleep(key: String, entity_id: int) -> bool:
	if world.building == null or not config.is_cot(str(world.building.get_pieces().get(entity_id, ""))):
		return false
	if world.survival != null and world.survival.is_dead(key):
		return false
	var p: Player = world.players.get_player_by_key(key) if world.players != null else null
	var cot := world.building.get_piece_node(entity_id)
	return p != null and cot != null and p.global_position.distance_to(cot.global_position) <= config.sleep_range


## Server: drop sleepers who walked off, died, left, or whose cot is gone; skip the night when all sleep.
func _validate_sleepers() -> void:
	var changed := false
	for key: String in sleepers.keys():
		if world.session.get_player_by_key(key) == null or not _can_sleep(key, int(sleepers[key])) or not is_night():
			sleepers.erase(key)
			changed = true
	if changed:
		_check_sleep()


func _check_sleep() -> void:
	var needed := 0
	for info: PlayerInfo in world.session.players.values():
		if world.survival == null or not world.survival.is_dead(info.player_key):
			needed += 1
	if needed > 0 and sleepers.size() >= needed and is_night():
		sleepers.clear()
		if time_of_day > config.wake_time:
			day += 1
			day_changed.emit(day)
		set_time(config.wake_time)
	_broadcast_sleep(sleepers.size(), needed)


func _broadcast_sleep(count: int, needed: int) -> void:
	_rpc_sleep_state.rpc(count, needed)


@rpc("authority", "call_local", "reliable")
func _rpc_sleep_state(count: int, needed: int) -> void:
	sleeping_count = count
	sleep_needed = needed
	sleep_changed.emit(count, needed)


func on_peer_left(info: PlayerInfo) -> void:
	if sleepers.erase(info.player_key) and is_server():
		_check_sleep.call_deferred()


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync(t: float, d: int) -> void:
	time_of_day = t
	day = d


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_reliable(t: float, d: int) -> void:
	time_of_day = t
	day = d
	_update_phase()
