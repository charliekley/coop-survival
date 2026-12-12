class_name GrowLightMachine
extends Machine
## Cheap powered grow light: growbeds within params.radius count as lit while it is powered
## (for indoor farming; outdoors the sun does the job).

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
	var metal := FarmMachine.material(Color(0.5, 0.52, 0.55), 0.5, 0.7)
	FarmMachine.part(self, FarmMachine.cyl(0.18, 0.22, 0.1), metal, Vector3(0, 0.05, 0))
	FarmMachine.part(self, FarmMachine.cyl(0.04, 0.04, 1.6, 8), metal, Vector3(0, 0.9, 0))
	FarmMachine.part(self, FarmMachine.cyl(0.04, 0.04, 0.7, 8), metal, Vector3(0.28, 1.72, 0), Vector3(0, 0, 70))
	FarmMachine.part(self, FarmMachine.cyl(0.32, 0.12, 0.16, 14), metal, Vector3(0.58, 1.76, 0), Vector3(0, 0, 8))
	_lamp = FarmMachine.part(self, FarmMachine.cyl(0.26, 0.26, 0.03, 14), FarmMachine.material(Color(0.2, 0.2, 0.2)), Vector3(0.58, 1.67, 0), Vector3(0, 0, 8))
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
	_lamp.material_override = FarmMachine.material(Color(1.0, 0.6, 1.0), 0.3, 0.0, 2.5) if powered \
		else FarmMachine.material(Color(0.2, 0.2, 0.2))
	_omni.visible = powered
