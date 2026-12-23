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

const VOICES := 6
const RANGE_SQ := 24.0 * 24.0
enum Drive { IDLE, RUN, FAULT }
var _mix_timer := 0.0
var _cue_cooldown := 0.0
var _states := {}
var _voices := {}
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
	_mix_timer -= delta
	_cue_cooldown -= delta
	if _mix_timer <= 0.0:
		_mix_timer = 0.2
		var listener := _world.get_local_player()
		if listener != null:
			_mix_machines(listener.global_position, _world.power.get_machines())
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
		"cache":
			return "door"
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

## The player hears a small set of nearby drives. Host power simulation is untouched.
static func family(behaviour: String) -> String:
	match behaviour:
		"generator_biomass", "extractor": return "rotor"
		"processor", "assembler", "recycler": return "press"
		"oxygenator", "recovery_pod", "atmospheric_processor": return "air"
		_: return "relay"


static func drive_state(m: Machine) -> int:
	if m.machine_def.behaviour == "generator_biomass":
		return Drive.RUN if m.powered else Drive.IDLE
	if m.status_text == "Output full":
		return Drive.FAULT
	if m.demand_now <= 0.0:
		return Drive.IDLE
	return Drive.RUN if m.powered else Drive.FAULT


static func cue(before: int, now: int, kind: String) -> String:
	if before < 0 or before == now:
		return ""
	if now == Drive.FAULT:
		return "drive_fault"
	if now == Drive.RUN:
		return "drive_" + kind + "_on"
	return "drive_" + kind + "_off" if before == Drive.RUN else ""


func _mix_machines(pos: Vector3, machines: Array[Machine]) -> void:
	var nearby := {}
	var selected: Array[Machine] = []
	var distances: Array[float] = []
	var event := ""
	var source: Machine
	var closest := INF
	for m in machines:
		if not Machine.wants_hum(m.machine_def):
			continue
		var d := pos.distance_squared_to(m.global_position)
		if d > RANGE_SQ:
			continue
		var id := m.entity_id
		var state := drive_state(m)
		nearby[id] = state
		var prior := int(_states.get(id, -1))
		if prior != state and _cue_cooldown <= 0.0 and d < closest:
			var sound := cue(prior,state,family(m.machine_def.behaviour))
			if sound != "" and (event != "drive_fault" or sound == event):
				event = sound
				source = m
				closest = d
		if state == Drive.RUN:
			# Give current voices a small advantage near the distance cutoff.
			var score := d * (0.84 if _voices.has(id) else 1.0)
			var slot := distances.bsearch(score,false)
			if slot < VOICES:
				distances.insert(slot,score)
				selected.insert(slot,m)
				if selected.size() > VOICES:
					distances.pop_back()
					selected.pop_back()
	_states = nearby
	if source != null:
		Sfx.play_3d(source,event,source.global_position)
		_cue_cooldown = 0.55
	var keep := {}
	for m in selected:
		# Moving a machine rebuilds its node and frees the voice under it, so check before casting.
		var kept: Variant = _voices.get(m.entity_id)
		var voice: AudioStreamPlayer3D = kept if is_instance_valid(kept) else null
		if voice == null:
			voice = Sfx.play_3d(m,"drive_" + family(m.machine_def.behaviour) + "_run",m.global_position)
			if voice != null:
				voice.seek(fposmod(float(m.entity_id)*0.317,2.0))
		if voice != null:
			keep[m.entity_id] = voice
	for id: int in _voices:
		if not keep.has(id) and is_instance_valid(_voices[id]):
			Sfx.stop(_voices[id])
	_voices = keep
