class_name DoorPiece
extends StructurePiece
## Wall with a doorway and a sliding door panel. Open/close is requested through the BuildService
## (server flips the state and replicates it). A closed door blocks (structure layer); an open one doesn't.

const DOOR_SOUND := "door"
enum Mode { MANUAL, SENSOR, AIRLOCK }
@export var mode := Mode.MANUAL
var _leaves: Array[Node3D] = []
var clear_time := 0.0
var hold_closed := false
var is_open: bool = false

var _door_body: StaticBody3D
var _door_shape: CollisionShape3D
var _interactable: Interactable
var _tween: Tween


func _ready() -> void:
	super._ready()
	_build_door()
	_apply(false)


## Server-only contract hooks (state of this entity).
func serialize_entity() -> Dictionary:
	return {"open": is_open}


func deserialize_entity(data: Dictionary) -> void:
	set_open(bool(data.get("open", false)), false)


## Every peer: replicated state from the BuildService (spawn data / door toggles).
func apply_replicated_state(data: Dictionary) -> void:
	var next := bool(data.get("open", false))
	if next != is_open:
		set_open(next, true)


func set_open(open: bool, animate: bool = true) -> void:
	var changed := open != is_open
	is_open = open
	if _door_body != null:
		_apply(animate and changed)


func _build_door() -> void:
	var dw := config.door_width
	var dh := config.door_height
	_door_body = StaticBody3D.new()
	_door_body.name = "Door"
	_door_body.collision_layer = collision_layer
	_door_body.collision_mask = 0
	_door_body.position = Vector3(0, dh / 2.0, 0)
	add_child(_door_body)
	_door_shape = _collider(Vector3.ZERO, Vector3(dw, dh, config.door_thickness), Basis.IDENTITY, _door_body)
	if mode != Mode.MANUAL:
		for side: float in [-1.0, 1.0]:
			var leaf := Node3D.new()
			leaf.scale.z = 0.72
			leaf.position = Vector3(side * dw * 0.25, dh * 0.5, 0)
			if side < 0:
				leaf.rotation.y = PI
			add_child(leaf)
			_leaves.append(leaf)
			if DisplayServer.get_name() != "headless":
				SalvageModel.new().attach(leaf, "sensor_leaf" if mode == Mode.SENSOR else "seal_leaf")
	else:
		_box(Vector3.ZERO, Vector3(dw - 0.04, dh - 0.04, config.door_thickness), materials.panel, Basis.IDENTITY, _door_body)
		_box(Vector3(0, 0.0, 0), Vector3(dw - 0.04, 0.1, config.door_thickness + 0.02), materials.accent, Basis.IDENTITY, _door_body)
		_box(Vector3(0, dh * 0.2, 0), Vector3(dw * 0.5, dh * 0.3, config.door_thickness + 0.02), materials.glass, Basis.IDENTITY, _door_body)
	_interactable = Interactable.new()
	_interactable.name = "DoorInteractable"
	_interactable.max_distance = config.door_interact_range
	_interactable.interacted.connect(_on_interacted)
	add_child(_interactable)


func _apply(animate: bool) -> void:
	_interactable.prompt = "Close door" if is_open else "Open door"
	_door_shape.disabled = is_open
	if mode == Mode.AIRLOCK:
		_interactable.prompt = "Seal airlock" if is_open else "Cycle airlock"
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
	if animate and is_inside_tree():
		Sfx.play_3d(self, DOOR_SOUND, global_position)
		_tween = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if mode == Mode.MANUAL:
		_slide(_door_body, config.door_width if is_open else 0.0)
	else:
		for i in _leaves.size():
			_slide(_leaves[i], (-1.0 if i == 0 else 1.0) * config.door_width * (0.76 if is_open else 0.25))


func _slide(panel: Node3D, x: float) -> void:
	if _tween != null:
		_tween.tween_property(panel, "position:x", x, config.door_slide_time)
	else:
		panel.position.x = x


func _on_interacted(_player: Player) -> void:
	var w := World.of(self)
	if w != null and w.building != null:
		w.building.request_toggle_door(int(get_meta("entity_id", 0)))
