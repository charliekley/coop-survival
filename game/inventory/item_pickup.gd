class_name ItemPickup
extends StaticBody3D
## A dropped stack lying in the world (spawned by InventoryService through a MultiplayerSpawner).
## Stylized small crate tinted by ItemDef.color. Interacting asks the server to hand the items over.

const LAYER_INTERACTABLE: int = 8

@export var crate_size: float = 0.32
@export var spin_speed: float = 1.2
@export var bob_height: float = 0.05
@export var bob_speed: float = 2.0
@export var interact_distance: float = 3.5

var entity_id: int = 0
var item_id: String = ""
var count: int = 0

var _visual: Node3D
var _t: float = 0.0


## `on_interact` is called as on_interact.call(entity_id) on the local client.
func setup(p_entity_id: int, p_item: String, p_count: int, pos: Vector3, on_interact: Callable) -> void:
	entity_id = p_entity_id
	item_id = p_item
	count = p_count
	name = "Pickup_%d" % p_entity_id
	position = pos
	collision_layer = LAYER_INTERACTABLE
	collision_mask = 0
	var def := Content.get_item(p_item)
	var color: Color = def.color if def else Color(0.8, 0.8, 0.8)
	var label := Content.item_name(p_item)

	_visual = Node3D.new()
	_visual.name = "Visual"
	_visual.position = Vector3(0, crate_size * 0.6, 0)
	add_child(_visual)
	var crate := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3.ONE * crate_size
	crate.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.6
	crate.material_override = mat
	_visual.add_child(crate)
	var band := MeshInstance3D.new()
	var band_mesh := BoxMesh.new()
	band_mesh.size = Vector3(crate_size * 1.08, crate_size * 0.22, crate_size * 1.08)
	band.mesh = band_mesh
	var band_mat := StandardMaterial3D.new()
	band_mat.albedo_color = color.darkened(0.5)
	band_mat.emission_enabled = true
	band_mat.emission = color
	band_mat.emission_energy_multiplier = 0.4
	band.material_override = band_mat
	_visual.add_child(band)

	var shape := BoxShape3D.new()
	shape.size = Vector3.ONE * crate_size * 1.6
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = Vector3(0, crate_size * 0.6, 0)
	add_child(col)

	var it := Interactable.new()
	it.name = "Interactable"
	it.prompt = "Pick up %s" % label if count <= 1 else "Pick up %s x%d" % [label, count]
	it.max_distance = interact_distance
	it.target_id = entity_id
	it.interacted.connect(func(_p: Player) -> void: on_interact.call(entity_id))
	add_child(it)
	_t = float(entity_id)


func _process(delta: float) -> void:
	_t += delta
	_visual.rotation.y += spin_speed * delta
	_visual.position.y = crate_size * 0.6 + sin(_t * bob_speed) * bob_height
