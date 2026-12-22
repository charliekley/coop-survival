class_name CacheVisual
extends Node3D
## An emergency supply case from the Meridian (ResourceNodeDef.placement "cache"): a skid-mounted ivory
## case in its section's colour, with a mast, pennant and amber lamp that can be seen from the trail. Two
## draw calls (case and lid), no light and no per-frame work. The lid swings up when somebody opens it.

const PLACEMENT := "cache"
const COLLISION := Vector2(0.62, 0.78)
const HINGE := Vector3(0.0, 0.56, -0.3)
const OPEN_ANGLE := -1.85
const OPEN_S := 0.55
const CASE_PREFIX := "supply_"
const LID := "supply_lid_"

var _lid: Node3D
var _tween: Tween
var _open: bool = false


func _init(def: ResourceNodeDef) -> void:
	name = "Visual"
	SalvageModel.new().attach_tinted(self, CASE_PREFIX + def.id, def.color)
	_lid = Node3D.new()
	_lid.name = "Lid"
	_lid.position = HINGE
	add_child(_lid)
	SalvageModel.new().attach_tinted(_lid, LID + def.id, def.color)


func set_open(open: bool) -> void:
	if open == _open:
		return
	_open = open
	if _tween != null and _tween.is_valid():
		_tween.kill()
	var angle := OPEN_ANGLE if open else 0.0
	if not is_inside_tree():
		_lid.rotation.x = angle
		return
	_tween = create_tween()
	_tween.tween_property(_lid, "rotation:x", angle, OPEN_S).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func is_open() -> bool:
	return _open
