class_name SoundLibrary
extends Resource
## Data table `sound_id -> SoundDef`. The shipped table is `assets/audio/sound_library.tres`.

@export var sounds: Array[SoundDef] = []

var _by_id: Dictionary = {}


func find(sound_id: String) -> SoundDef:
	if _by_id.is_empty():
		for s: SoundDef in sounds:
			_by_id[s.id] = s
	return _by_id.get(sound_id) as SoundDef


func get_ids() -> PackedStringArray:
	var out := PackedStringArray()
	for s: SoundDef in sounds:
		out.append(s.id)
	return out
