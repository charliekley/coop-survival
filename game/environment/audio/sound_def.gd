class_name SoundDef
extends Resource
## One row of the sound table: a stable `id` that other systems pass to `Sfx`, and how to play it.

@export var id: String = ""
@export var stream: AudioStream
@export var bus: StringName = &"SFX"
@export_range(-40.0, 12.0, 0.5) var volume_db: float = 0.0
## Random pitch scale spread (+/-), keeps repeated sounds from sounding mechanical.
@export_range(0.0, 0.5, 0.01) var pitch_variation: float = 0.05
## Looping sounds are not freed automatically; the caller owns the returned player.
@export var loop: bool = false
## 3D only: distance at which the sound is inaudible.
@export var max_distance: float = 40.0
@export var unit_size: float = 8.0
