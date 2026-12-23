class_name Sfx
extends RefCounted
## Fire-and-forget sound helper for every system.
##
##   Sfx.play_3d(self, "gather_rock", hit_position)   # parent: any Node3D in the tree
##   Sfx.play_ui(self, "ui_click")                     # any node in the tree
##
## One-shots free themselves when finished. Sounds marked `loop` in the table (scan_loop, machine_hum)
## are NOT freed: keep the returned player and call `Sfx.stop(player)` when done.
## Returns null (and does nothing) on headless runs, for unknown ids, or if the parent is not in a tree.
## The only static state is the immutable, shared sound table (not session state).

const LIBRARY_PATH: String = "res://assets/audio/sound_library.tres"

static var _library: SoundLibrary


## Releases the cached sound table (App calls this at exit).
static func clear_cache() -> void:
	_library = null


static func get_library() -> SoundLibrary:
	if _library == null:
		_library = load(LIBRARY_PATH) as SoundLibrary
	return _library


static func is_available() -> bool:
	return DisplayServer.get_name() != "headless"


static func play_3d(parent_node: Node3D, sound_id: String, pos: Vector3) -> AudioStreamPlayer3D:
	if not is_available() or parent_node == null or not parent_node.is_inside_tree():
		return null
	var def := get_library().find(sound_id)
	if def == null or def.stream == null:
		push_warning("Sfx: unknown sound id '%s'" % sound_id)
		return null
	var p := AudioStreamPlayer3D.new()
	p.stream = _prepare_stream(def)
	p.bus = def.bus
	p.volume_db = def.volume_db
	p.pitch_scale = _pitch(def)
	p.max_distance = def.max_distance
	p.unit_size = def.unit_size
	parent_node.add_child(p)
	p.global_position = pos
	if not def.loop:
		p.finished.connect(p.queue_free)
	p.play()
	return p


static func play_ui(node: Node, sound_id: String) -> AudioStreamPlayer:
	if not is_available() or node == null or not node.is_inside_tree():
		return null
	var def := get_library().find(sound_id)
	if def == null or def.stream == null:
		push_warning("Sfx: unknown sound id '%s'" % sound_id)
		return null
	var p := AudioStreamPlayer.new()
	p.stream = _prepare_stream(def)
	p.bus = def.bus
	p.volume_db = def.volume_db
	p.pitch_scale = _pitch(def)
	node.add_child(p)
	if not def.loop:
		p.finished.connect(p.queue_free)
	p.play()
	return p


## Stops and frees a player returned by play_3d/play_ui (loops).
static func stop(player: Node) -> void:
	if player != null and is_instance_valid(player):
		player.queue_free()


## Returns a copy of the stream with the loop flag applied (imported WAVs do not loop by default).
static func make_looping(stream: AudioStream) -> AudioStream:
	var wav := stream as AudioStreamWAV
	if wav == null:
		return stream
	var copy := wav.duplicate() as AudioStreamWAV
	copy.loop_mode = AudioStreamWAV.LOOP_FORWARD
	copy.loop_begin = 0
	copy.loop_end = wav.data.size() / _bytes_per_frame(wav)
	return copy


static func _prepare_stream(def: SoundDef) -> AudioStream:
	return make_looping(def.stream) if def.loop else def.stream


static func _bytes_per_frame(wav: AudioStreamWAV) -> int:
	var ch := 2 if wav.stereo else 1
	match wav.format:
		AudioStreamWAV.FORMAT_8_BITS:
			return ch
		AudioStreamWAV.FORMAT_16_BITS:
			return 2 * ch
	return 2 * ch


static func _pitch(def: SoundDef) -> float:
	# Cosmetic randomness only (not gameplay): the global RNG is fine here.
	return 1.0 + randf_range(-def.pitch_variation, def.pitch_variation)
