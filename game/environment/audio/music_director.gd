class_name MusicDirector
extends Node
## Local-only adaptive score on the Music bus. Loops of one length, key and tempo play sample-locked in a
## single AudioStreamSynchronized; MusicMixer decides their gains. Quiet stretches stop the player
## altogether. Stingers (scan, landmark, story) wait for the next beat and duck the loops.
##
## Danger is read from replicated creature state only (kind, animation, distance), so it works the same
## on clients. A disguised ambusher adds none: the music must not give it away.

const CONFIG_PATH: String = "res://game/environment/audio/music_config.tres"
const SILENT_DB: float = -60.0
const BUS: StringName = &"Music"
const HUNTERS: PackedStringArray = [Creature.PREDATOR, Creature.GUARDIAN, Creature.AMBUSHER]
const HUNTING: PackedInt32Array = [CreatureAI.Anim.STALK, CreatureAI.Anim.RUN, CreatureAI.Anim.POUNCE,
	CreatureAI.Anim.ATTACK, CreatureAI.Anim.EMERGE]
const STINGER_FILES: Dictionary = {"scan": "sting_scan", "place": "sting_place", "story": "sting_story"}
const PRIORITY: Dictionary = {"scan": 0, "place": 1, "story": 2}

## A stinger of `kind` started (tests, debug).
signal stinger_started(kind: String)

@export var config: MusicConfig

var mixer := MusicMixer.new()
var _env: GameEnvironment
var _world: World
var _player: AudioStreamPlayer
var _sync: AudioStreamSynchronized
var _stinger: AudioStreamPlayer
var _stingers: Dictionary = {}
var _queued: String = ""
var _ready_at: Dictionary = {}
var _clock: float = 0.0
var _sample_in: float = 0.0
var _duck: float = 0.0
var _found: Dictionary = {}
var _first_sample: bool = true
var _awe: float = 0.0


func setup(env: GameEnvironment) -> void:
	_env = env
	_world = World.of(env)
	if config == null:
		config = load(CONFIG_PATH) as MusicConfig
	if config == null:
		config = MusicConfig.new()
	mixer.setup(config, env.world_seed)
	_found.clear()
	_first_sample = true
	if _player == null:
		_build_players()
	_connect_story()


func _build_players() -> void:
	_sync = AudioStreamSynchronized.new()
	_sync.stream_count = MusicMixer.Layer.COUNT
	for i in MusicMixer.Layer.COUNT:
		_sync.set_sync_stream(i, _load_loop(MusicMixer.FILES[i]))
		_sync.set_sync_stream_volume(i, SILENT_DB)
	_player = _make_player("Score", config.volume_db)
	_player.stream = _sync
	_stinger = _make_player("Stinger", config.stinger_volume_db)
	for kind: String in STINGER_FILES:
		_stingers[kind] = _load(str(STINGER_FILES[kind]))


func _make_player(node_name: String, volume: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = node_name
	p.bus = BUS
	p.volume_db = volume
	add_child(p)
	return p


func _load(file: String) -> AudioStream:
	var path := MusicConfig.DIR + file + ".ogg"
	return load(path) as AudioStream if ResourceLoader.exists(path) else null


func _load_loop(file: String) -> AudioStream:
	var ogg := _load(file) as AudioStreamOggVorbis
	if ogg != null:
		ogg.loop = true
	return ogg


func _connect_story() -> void:
	if _world == null or _world.unlocks == null or _world.story == null:
		return
	if not _world.unlocks.scan_completed.is_connected(_on_scan_completed):
		_world.unlocks.scan_completed.connect(_on_scan_completed)
	if not _world.story.log_collected.is_connected(_on_log_collected):
		_world.story.log_collected.connect(_on_log_collected)


## 0..1 presence of something vast (the horizon giant); fades the open "awe" layer in.
func set_awe(amount: float) -> void:
	_awe = clampf(amount, 0.0, 1.0)


func is_playing() -> bool:
	return _player != null and _player.playing


func _process(delta: float) -> void:
	if _player == null or _world == null:
		return
	_clock += delta
	_sample_in -= delta
	if _sample_in <= 0.0:
		_sample_in = config.sample_interval_s
		_sample()
	var muted := float(Settings.get_value("vol_music", 1.0)) <= 0.0
	var position := fposmod(_player.get_playback_position(), config.loop_s) if _player.playing else 0.0
	mixer.advance(delta, position)
	_duck = move_toward(_duck, config.duck_db if _stinger.playing else 0.0, delta * 12.0)
	if mixer.playing and not muted:
		for i in MusicMixer.Layer.COUNT:
			_sync.set_sync_stream_volume(i, maxf(SILENT_DB, linear_to_db(maxf(mixer.gains[i], 0.0001)) + _duck))
		if not _player.playing:
			_player.play()
	elif _player.playing:
		_player.stop()
	if _queued != "":
		_try_stinger(position, muted)


func _sample() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var p := cam.global_position
	mixer.night = smoothstep(0.3, 0.7, _env.get_night_glow())
	mixer.biomes = _env.get_biome_blend(p.x, p.z)
	mixer.home = _world.is_sheltered(p) or _env.is_in_pod_air(p)
	mixer.danger = _danger(p) * (config.sheltered_danger if mixer.home else 1.0)
	mixer.awe = _awe
	_look_for_landmarks(p)


## The nearest creature that is visibly after someone.
func _danger(p: Vector3) -> float:
	if _world.creatures == null:
		return 0.0
	var best := 0.0
	for node: Node3D in _world.creatures.get_creature_nodes():
		var c := node as Creature
		if c == null or c.def == null or not HUNTERS.has(c.def.behaviour) or not HUNTING.has(c.anim):
			continue
		best = maxf(best, MusicMixer.danger_at(c.global_position.distance_to(p), config.danger_near, config.danger_far))
	return best


## Coming near a landmark for the first time this session (not those you load in beside).
func _look_for_landmarks(p: Vector3) -> void:
	for id: String in _env.get_landmarks():
		if _found.has(id):
			continue
		var at := _env.get_poi(id)
		if Vector2(at.x - p.x, at.z - p.z).length() < config.landmark_range:
			_found[id] = true
			if not _first_sample:
				play_stinger("place")
	_first_sample = false


func _on_scan_completed(key: String, scannable_id: String, _unlocked: PackedStringArray) -> void:
	if _world != null and key == _world.local_player_key():
		play_stinger(kind_for_scan(scannable_id))


static func kind_for_scan(scannable_id: String) -> String:
	if scannable_id.begins_with("landmark_") or scannable_id in ["alien_artifact", "tender_relic", "bio_cradleback"]:
		return "place"
	return "scan"


func _on_log_collected(key: String, _log_id: String) -> void:
	if _world != null and key == _world.local_player_key():
		play_stinger("story")


## Queues a stinger for the next beat. A more important one replaces a waiting one; each kind has a cooldown.
func play_stinger(kind: String) -> bool:
	if not STINGER_FILES.has(kind) or _clock < float(_ready_at.get(kind, 0.0)):
		return false
	if _queued != "" and int(PRIORITY[_queued]) >= int(PRIORITY[kind]):
		return false
	_queued = kind
	return true


func _try_stinger(position: float, muted: bool) -> void:
	if _player.playing and not mixer.on_beat(position):
		return
	var kind := _queued
	_queued = ""
	_ready_at[kind] = _clock + float(config.get(kind + "_cooldown_s"))
	if muted or _stingers.get(kind) == null:
		return
	_stinger.stream = _stingers[kind]
	_stinger.play()
	stinger_started.emit(kind)


func _exit_tree() -> void:
	# Stop before the AudioServer shuts down, or the playbacks are reported as leaked.
	for p: AudioStreamPlayer in [_player, _stinger]:
		if p != null:
			p.stop()
			p.stream = null
	_stingers.clear()
	_sync = null
