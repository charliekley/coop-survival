class_name GrowLightMachine
extends Machine
## Cheap powered grow light: growbeds within params.radius count as lit while it is powered
## (for indoor farming; outdoors the sun does the job).

## Model: tools/blender/base_machines.py.
const MODEL := "res://assets/models/power/grow_light.glb"
const LAMP_AT := Vector3(0.575, 1.70, 0.0)
const LAMP_ON := "res://assets/materials/power/grow_lamp_on.tres"
const LAMP_OFF := "res://assets/materials/power/grow_lamp_off.tres"

var _lamp: MeshInstance3D
var _omni: OmniLight3D
var _shown_powered: int = -1


func radius() -> float:
	return float(machine_def.params.get("radius", 3.0)) if machine_def != null else 0.0


func lights(pos: Vector3) -> bool:
	return powered and global_position.distance_to(pos) <= radius()


func pre_tick(_delta: float) -> void:
	_wants_power = true


func machine_tick(_delta: float) -> void:
	set_status("Lighting" if powered else "No power")


func on_placed(p_world: World, p_entity_id: int) -> void:
	super.on_placed(p_world, p_entity_id)
	if world != null and world.wants_visuals():
		_build_visuals()
		set_process(true)


func _build_visuals() -> void:
	PropModel.add_part(self, MODEL, "Model")
	_lamp = PropModel.add_part(self, MODEL, "Lamp", LAMP_AT, load(LAMP_OFF) as Material)
	_omni = OmniLight3D.new()
	_omni.omni_range = radius() + 1.0
	_omni.light_color = Color(0.9, 0.55, 0.95)
	_omni.shadow_enabled = false
	_omni.visible = false
	_omni.position = Vector3(0.58, 1.5, 0)
	add_child(_omni)


func _process(_delta: float) -> void:
	var state := 1 if powered else 0
	if _lamp == null or state == _shown_powered:
		return
	_shown_powered = state
	_lamp.material_override = load(LAMP_ON if powered else LAMP_OFF) as Material
	_omni.visible = powered
