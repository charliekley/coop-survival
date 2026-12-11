class_name PodBunkPiece
extends CotPiece
## The escape pod's built-in bunk: a sleeping cot (sleep, respawn point) drawn by its PropModel child
## (tools/blender/pod.py) instead of the cot's own boxes. BuildService places it as a pod fixture; it
## can't be built or taken down.


func _box(_size: Vector3, _pos: Vector3, _color: Color) -> void:
	pass
