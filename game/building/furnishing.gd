extends StaticBody3D
## Each furnishing uses a single collision box, also used for the placement preview.
const SIZES := {
	"field_desk": Vector3(1.5, 1.26, 1.16),
	"supply_shelf": Vector3(1.12, 1.89, 0.52),
	"pot": Vector3(0.66, 1.22, 0.66),
	"specimen_case": Vector3(0.82, 1.48, 0.82),
	"sunset_print": Vector3(1.06, 1.9, 0.25),
}
@export var design := "pot"


func get_local_bounds() -> AABB:
	var size: Vector3 = SIZES[design]
	return AABB(Vector3(-size.x * 0.5, 0, -size.z * 0.5), size)


func _ready() -> void:
	var bounds := get_local_bounds()
	var shape := BoxShape3D.new()
	shape.size = bounds.size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position = bounds.get_center()
	add_child(collider)
	if DisplayServer.get_name() == "headless":
		return
	SalvageModel.new().attach(self, design)
	if design == "specimen_case":
		var cover := MeshInstance3D.new()
		var glass := BoxMesh.new()
		glass.size = Vector3(0.74, 0.87, 0.74)
		cover.mesh = glass
		cover.position.y = 1.0
		cover.material_override = StructurePiece.glass_material()
		cover.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(cover)
