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
	if DisplayServer.get_name() != "headless":
		var case_model := MeshInstance3D.new()
		case_model.mesh = _model()
		add_child(case_model)
	interactable = Interactable.new()
	interactable.prompt = "Recover backpack"
	add_child(interactable)


static var _cached: ArrayMesh


static func _model() -> ArrayMesh:
	if _cached != null:
		return _cached
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var graphite := Color("203144")
	var orange := Color("f07725")
	var ivory := Color("ece7cd")
	_panel(st, Vector3(0,.205,0), Vector3(.45,.35,.28), orange)
	for y in [.04,.36]:
		_panel(st, Vector3(0,y,0), Vector3(.5,.07,.32), graphite)
	for side in [-1,1]:
		_panel(st, Vector3(.155*side,.2,0), Vector3(.048,.4,.33), graphite)
		_panel(st, Vector3(.155*side,.23,0), Vector3(.065,.054,.34), ivory)
		_panel(st, Vector3(.09*side,.435,0), Vector3(.04,.09,.05), graphite)
	_panel(st, Vector3(0,.474,0), Vector3(.22,.04,.054), ivory)
	_panel(st, Vector3(0,.213,0), Vector3(.17,.058,.307), ivory)
	_panel(st, Vector3(0,.213,0), Vector3(.058,.17,.31), ivory)
	var finish := StandardMaterial3D.new()
	finish.vertex_color_use_as_albedo = true
	finish.vertex_color_is_srgb = true
	finish.roughness = .72
	st.index()
	st.set_material(finish)
	_cached = st.commit()
	return _cached


static func _panel(st: SurfaceTool, at: Vector3, size: Vector3, color: Color) -> void:
	var part := BoxMesh.new()
	part.size = size
	var a := part.get_mesh_arrays()
	for i: int in a[Mesh.ARRAY_INDEX]:
		st.set_color(color)
		st.set_normal(a[Mesh.ARRAY_NORMAL][i])
		st.add_vertex(at + a[Mesh.ARRAY_VERTEX][i])


static func clear_cache() -> void:
	_cached = null
