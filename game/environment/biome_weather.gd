class_name BiomeWeather
extends Node
## Each biome's own weather (drizzle, spore fog, dust gale, static haze) next to the planet-wide dust
## storms. The host runs one WeatherSpell per biome; peers get a reliable update when one starts or ends
## and count it down themselves. A dust storm pushes the local weather aside while it lasts.
##
## A child of TimeService, created in code under a fixed name ("Weather") on every peer. Saved under
## "weather" in the time service's data; old saves simply start with calm skies.

## Everyone: biome `biome` (BiomeMap.Biome) started or ended a spell.
signal weather_changed(biome: int)

const DEFAULT_CONFIG_PATH: String = "res://game/environment/weather_config.tres"
const SEED_SALT: int = 4177
const BIOMES: int = 4
const EPS: float = 0.001

@export var config: WeatherConfig

## One per biome (BiomeMap order).
var spells: Array[WeatherSpell] = []
var _time: TimeService
var _amounts: Vector4 = Vector4.ZERO


func _ready() -> void:
	_ensure()


func _ensure() -> void:
	if config == null:
		config = load(DEFAULT_CONFIG_PATH) as WeatherConfig
	if config == null:
		config = WeatherConfig.new()
	while config.biomes.size() < BIOMES:
		config.biomes.append(WeatherSpec.new())


func setup(time_service: TimeService, seed_value: int) -> void:
	_ensure()
	_time = time_service
	spells.clear()
	for i in BIOMES:
		var s := WeatherSpell.new()
		s.setup(config.biomes[i], hash([seed_value, SEED_SALT, i]))
		spells.append(s)


## Every peer, every frame (TimeService). `auto` = this peer decides when the weather turns.
func advance(delta: float, auto: bool) -> void:
	if spells.size() < BIOMES:
		return
	for i in BIOMES:
		if spells[i].advance(delta, auto):
			_send(i)
			weather_changed.emit(i)
		_amounts[i] = spells[i].amount()
	_amounts *= 1.0 - _time.storm.intensity()


# --- Queries (every peer) ----------------------------------------------------------------------------

## Current amount (0..1) of each biome's weather, wherever you are.
func amounts() -> Vector4:
	return _amounts


## Amount of each biome's weather at `pos`: fades over the soft biome borders.
func amounts_at(pos: Vector3) -> Vector4:
	if _amounts.length_squared() < EPS * EPS or _time == null or _time.world == null or _time.world.environment == null:
		return Vector4.ZERO
	return _amounts * _time.world.environment.get_biome_blend(pos.x, pos.z)


func solar_at(pos: Vector3) -> float:
	return _effect(pos, &"solar_mult")


func collector_at(pos: Vector3) -> float:
	return _effect(pos, &"collector_mult")


func wind_power_at(pos: Vector3) -> float:
	return _effect(pos, &"wind_power_mult")


## How far hunters notice someone at `pos` (1 = normal).
func sight_at(pos: Vector3) -> float:
	return _effect(pos, &"sight_mult")


func _effect(pos: Vector3, field: StringName) -> float:
	var local := amounts_at(pos)
	var out := 1.0
	for i in BIOMES:
		if local[i] > EPS:
			out *= lerpf(1.0, float(config.biomes[i].get(field)), local[i])
	return out


## Name of the weather around `pos` ("" when it is calm or barely there).
func name_at(pos: Vector3) -> String:
	if config.cave != null and _time != null and _time.world != null and _time.world.environment != null \
			and _time.world.environment.cave_depth(pos.x, pos.z) > 0.0:
		return config.cave.display_name
	var local := amounts_at(pos)
	var best := local.max_axis_index()
	return config.biomes[best].display_name if local[best] >= config.notice_amount else ""


## "Drizzle in 2:05" / "Drizzle clears in 0:40" for the biome at `pos`.
func forecast_at(pos: Vector3) -> String:
	if spells.size() < BIOMES or _time == null or _time.world == null or _time.world.environment == null:
		return ""
	var s := spells[_time.world.environment.get_biome(pos.x, pos.z)]
	var n := ceili(s.time_left)
	return "%s %s %d:%02d" % [s.spec.display_name, "clears in" if s.active else "in", floori(n / 60.0), n % 60]


# --- Server ------------------------------------------------------------------------------------------

## Server: start or stop a biome's weather now (tests, debug, story). Replicates like a natural change.
func server_set(biome: int, active: bool, seconds: float = -1.0, strength: float = -1.0) -> void:
	if _time == null or not _time.is_server() or biome < 0 or biome >= spells.size():
		return
	spells[biome].enter(active, seconds, strength)
	_send(biome)
	weather_changed.emit(biome)


func send_snapshot(peer_id: int) -> void:
	for i in spells.size():
		var s := spells[i]
		_rpc_spell.rpc_id(peer_id, i, s.active, s.time_left, s.length, s.strength)


func _send(biome: int) -> void:
	var s := spells[biome]
	_rpc_spell.rpc(biome, s.active, s.time_left, s.length, s.strength)


@rpc("authority", "call_remote", "reliable")
func _rpc_spell(biome: int, active: bool, left: float, length: float, strength: float) -> void:
	if biome < 0 or biome >= spells.size():
		return
	var changed := spells[biome].active != active
	spells[biome].restore(active, left, length, strength)
	if changed:
		weather_changed.emit(biome)


func serialize() -> Dictionary:
	var out: Dictionary = {}
	for i in spells.size():
		var s := spells[i]
		out[BiomeMap.IDS[i]] = [s.active, s.time_left, s.length, s.strength]
	return out


func deserialize(data: Variant) -> void:
	if not data is Dictionary:
		return
	for i in spells.size():
		var row: Variant = (data as Dictionary).get(BiomeMap.IDS[i])
		if row is Array and (row as Array).size() == 4:
			spells[i].restore(bool(row[0]), float(row[1]), float(row[2]), float(row[3]))
