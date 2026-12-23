class_name VehicleWreck
extends RefCounted
## The scannable vehicle and drone wrecks (ScanProps places them): model and collision box by scannable id.

const MODELS: Dictionary = {
	"scout_wreck": {"path": "res://assets/models/vehicles/scout_wreck.glb", "size": Vector3(2.0, 1.3, 3.0)},
	"drone_wreck": {"path": "res://assets/models/drone/drone_wreck.glb", "size": Vector3(1.5, 0.7, 1.6)},
	"crawler_hulk": {"path": "res://assets/models/vehicles/crawler_hulk.glb", "size": Vector3(3.6, 2.7, 6.6)},
}


static func has(id: String) -> bool:
	return MODELS.has(id)


static func get_size(id: String) -> Vector3:
	return MODELS[id]["size"]


## Adds the model (skipped headless).
static func attach(body: Node3D, id: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var mesh: Mesh = PropModel.load_meshes(str(MODELS[id]["path"])).get("Model")
	if mesh == null:
		return
	var mi := MeshInstance3D.new()
	mi.name = "Salvage"
	mi.mesh = mesh
	mi.material_override = PropModel.material(0.7)
	body.add_child(mi)
