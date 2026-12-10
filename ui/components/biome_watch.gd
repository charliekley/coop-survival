class_name BiomeWatch
extends Node
## Tells the UI when the local player walks into a different biome. The first reading is silent, and a
## new biome must hold for CONFIRM_CHECKS checks in a row so walking along a border doesn't spam.

signal biome_entered(biome: int)

const CHECK_INTERVAL_S := 1.0
const CONFIRM_CHECKS := 2

var world: World
var player: Player
var current: int = -1
var _candidate: int = -1
var _seen: int = 0
var _timer: float = 0.0


func _process(delta: float) -> void:
	_timer += delta
	if _timer < CHECK_INTERVAL_S:
		return
	_timer = 0.0
	if world == null or player == null or not is_instance_valid(player) or world.environment == null:
		return
	observe(world.environment.get_biome(player.global_position.x, player.global_position.z))


## Feeds one reading; emits biome_entered once a change is confirmed.
func observe(biome: int) -> void:
	if current < 0:
		current = biome
		return
	if biome == current:
		_candidate = -1
		_seen = 0
		return
	if biome != _candidate:
		_candidate = biome
		_seen = 0
	_seen += 1
	if _seen >= CONFIRM_CHECKS:
		current = biome
		_candidate = -1
		_seen = 0
		biome_entered.emit(biome)
