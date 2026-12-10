class_name Backpack
extends StaticBody3D
## Dropped on death: holds the dead player's inventory (container:<entity_id>). Interact to recover.
## Built entirely in code so SurvivalService's spawn function stays tiny.

const LAYER_INTERACTABLE := 8
const SIZE := Vector3(0.5, 0.4, 0.3)

var entity_id: int = 0
var interactable: Interactable


func _ready() -> void:
	set_meta("entity_id", entity_id)
	collision_layer = LAYER_INTERACTABLE
	collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = SIZE
	shape.shape = box
	shape.position.y = SIZE.y * 0.5
	add_child(shape)
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = SIZE
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.5, 0.15)
	bm.material = mat
	mesh.mesh = bm
	mesh.position.y = SIZE.y * 0.5
	add_child(mesh)
	interactable = Interactable.new()
	interactable.prompt = "Recover backpack"
	add_child(interactable)
