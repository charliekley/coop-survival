class_name CotPiece
extends StaticBody3D
## Sleeping cot: interact (E) to make it your respawn point; at night you also lie down. When every living player is in a cot, the night
## is skipped (TimeService does the server-side check). Visual + collision + interactable only.

const SIZE := Vector3(0.9, 0.45, 2.0)
const FRAME := Color(0.45, 0.48, 0.52)
const MATTRESS := Color(0.3, 0.55, 0.7)
const PILLOW := Color(0.9, 0.92, 0.94)

var interactable: Interactable


func _ready() -> void:
	collision_layer = 4
	collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = SIZE
	shape.shape = box
	shape.position.y = SIZE.y * 0.5
	add_child(shape)
	interactable = Interactable.new()
	interactable.name = "CotInteractable"
	interactable.prompt = "Set respawn / sleep"
	interactable.interacted.connect(_on_interacted)
	add_child(interactable)
	var w := World.of(self)
	if (w != null and not w.wants_visuals()) or DisplayServer.get_name() == "headless":
		return
	SalvageModel.new().attach(self, "cot")


func get_local_bounds() -> AABB:
	return AABB(Vector3(-SIZE.x * 0.5, 0, -SIZE.z * 0.5), SIZE)


func _on_interacted(_player: Player) -> void:
	var w := World.of(self)
	if w == null or w.time_service == null:
		return
	var id := int(get_meta("entity_id", 0))
	if w.survival != null:
		w.survival.request_set_respawn(id)
	if not w.time_service.is_night():
		w.request_ui("message", {"text": "You can only sleep at night."})
		return
	w.time_service.request_sleep(id)
