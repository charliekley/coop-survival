class_name WorldAudio
extends Node
## Plays gameplay sounds for the LOCAL peer by listening to service signals (never mutates state).
## Added to every World by World._ready(); does nothing on headless runs (Sfx is a no-op there).
## OWNER: lead (integration glue between systems and agent F's Sfx library).

## Oxygen fraction below which the low-oxygen beep plays.
@export var low_oxygen_fraction: float = 0.25
## Seconds between low-oxygen beeps.
@export var low_oxygen_beep_interval_s: float = 1.6
## Minimum health drop (points) that plays the hurt sound.
@export var hurt_threshold: float = 0.5

var _world: World
var _last_health: float = -1.0
var _low_o2: bool = false
var _beep_accum: float = 0.0
var _piece_positions: Dictionary = {}  # entity_id -> Vector3, so removals know where to play
var _scan_loop: AudioStreamPlayer


func _ready() -> void:
	_world = World.of(self)
	if _world == null or not Sfx.is_available():
		set_process(false)
		return
	_world.players.player_spawned.connect(_on_player_spawned)
	_world.gathering.harvested.connect(_on_harvested)
	_world.crafting.craft_finished.connect(_on_craft_finished)
	_world.building.piece_placed.connect(_on_piece_placed)
	_world.building.piece_removed.connect(_on_piece_removed)
	_world.unlocks.scan_completed.connect(_on_scan_completed)
	_world.unlocks.scan_progress.connect(_on_scan_progress)
	_world.survival.stats_changed.connect(_on_stats_changed)
	_world.story.log_collected.connect(_on_log_collected)


func _process(delta: float) -> void:
	if not _low_o2:
		_beep_accum = 0.0
		return
	_beep_accum += delta
	if _beep_accum >= low_oxygen_beep_interval_s:
		_beep_accum = 0.0
		Sfx.play_ui(self, "low_oxygen_beep")


func _is_local(player_key: String) -> bool:
	return player_key == _world.local_player_key()


func _on_player_spawned(p: Player) -> void:
	# Footsteps of every player (you hear your friend walking), positioned in 3D.
	p.footstep.connect(func(surface: String) -> void:
		if is_instance_valid(p):
			var pos := p.global_position
			var indoor := _world.is_sheltered(pos + Vector3.UP * 0.45)
			var biome := "" if indoor or surface == "metal" else _world.environment.get_biome_id(pos.x,pos.z)
			var side := int(p.get_meta(&"step_side", 0))
			p.set_meta(&"step_side", 1 - side)
			Sfx.play_3d(_world, step_sound(surface, biome, indoor, side), pos))


static func step_sound(surface: String, biome: String, indoor: bool, side: int) -> String:
	var material := surface
	if indoor:
		material = "cabin"
	elif material == "ground":
		match biome:
			"badlands": material = "sand"
			"barrens": material = "stone"
			"meadow", "grove": material = "leaves"
	if material in ["cabin","leaves","sand","metal","stone"]:
		return "footstep_" + material + str(side % 2)
	return "footstep_ground"


## Plays the per-hit gather sound for a resource node (called by GatherService's hit fx, every peer).
func play_gather_hit(node_id: int) -> void:
	var def := _world.gathering.get_node_def(node_id)
	if def == null:
		return
	Sfx.play_3d(_world, gather_sound_for(def), _world.gathering.get_node_position(node_id))


static func gather_sound_for(def: ResourceNodeDef) -> String:
	match def.placement:
		"flora":
			return "gather_plant"
		"debris":
			return "gather_metal"
		_:
			return "gather_rock"


func _on_harvested(player_key: String, _node_id: int, _drops: Dictionary) -> void:
	if _is_local(player_key):
		Sfx.play_ui(self, "item_pickup")


func _on_craft_finished(player_key: String, _recipe_id: String) -> void:
	if _is_local(player_key):
		Sfx.play_ui(self, "craft_done")


func _on_piece_placed(entity_id: int, _piece_id: String) -> void:
	var n := _world.building.get_piece_node(entity_id)
	if n == null:
		return
	_piece_positions[entity_id] = n.global_position
	# Skip the burst of restored pieces while a world is still loading.
	if _world.is_configured():
		Sfx.play_3d(_world, "build_place", n.global_position)


func _on_piece_removed(entity_id: int) -> void:
	if _piece_positions.has(entity_id):
		Sfx.play_3d(_world, "build_remove", _piece_positions[entity_id])
		_piece_positions.erase(entity_id)


func _on_scan_completed(player_key: String, _scannable_id: String, _unlocked: PackedStringArray) -> void:
	if _is_local(player_key):
		Sfx.play_ui(self, "scan_done")


## Local scanner beam: loop while a scan is in progress (fraction -1 = idle).
func _on_scan_progress(_scannable_id: String, fraction: float) -> void:
	if fraction >= 0.0 and _scan_loop == null:
		_scan_loop = Sfx.play_ui(self, "scan_loop")
	elif fraction < 0.0 and _scan_loop != null:
		Sfx.stop(_scan_loop)
		_scan_loop = null


func _on_log_collected(player_key: String, _log_id: String) -> void:
	if _is_local(player_key):
		Sfx.play_ui(self, "item_pickup")


func _on_stats_changed(player_key: String, stats: Dictionary) -> void:
	if not _is_local(player_key):
		return
	var health := float(stats.get("health", 0.0))
	if _last_health >= 0.0 and _last_health - health >= hurt_threshold and not bool(stats.get("dead", false)):
		Sfx.play_ui(self, "player_hurt")
	_last_health = health
	var max_o2 := maxf(1.0, float(stats.get("max_oxygen", 1.0)))
	_low_o2 = not bool(stats.get("dead", false)) and float(stats.get("oxygen", max_o2)) / max_o2 < low_oxygen_fraction
