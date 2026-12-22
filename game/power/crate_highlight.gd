class_name CrateHighlight
extends Node3D
## Local-only markers that outline storage crates through walls for a few seconds, each with a count.
## One shared mesh and material; no lights, no physics. Created by the Logistics Terminal screen.

const LIFETIME_S := 12.0
const FADE_S := 1.5
const MAX_CRATES := 24
const NODE_NAME := "CrateHighlight"
const TINT := Color(0.38, 0.95, 0.82, 0.85)
## Outline of a storage crate (its model is 1.5 x 1.02 x 1.1 m), slightly larger.
const FRAME := AABB(Vector3(-0.82, -0.04, -0.62), Vector3(1.64, 1.16, 1.24))
const EDGE := 0.035

static var _mesh: ArrayMesh

var _left := LIFETIME_S
var _material: StandardMaterial3D
var _labels: Array[Label3D] = []


## Replaces any earlier highlight under `parent`. `targets` = [[Transform3D, text], ...].
static func show_on(parent: Node, targets: Array) -> CrateHighlight:
	var old := parent.get_node_or_null(NODE_NAME)
	if old != null:
		parent.remove_child(old)
		old.queue_free()
	if targets.is_empty():
		return null
	var h := CrateHighlight.new()
	h.name = NODE_NAME
	h.top_level = true
	parent.add_child(h)
	h._build(targets)
	return h


func _build(targets: Array) -> void:
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.no_depth_test = true
	_material.disable_fog = true
	_material.albedo_color = TINT
	if _mesh == null:
		_mesh = _outline()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _mesh
	mm.instance_count = mini(targets.size(), MAX_CRATES)
	for i in mm.instance_count:
		var at: Transform3D = targets[i][0]
		mm.set_instance_transform(i, at)
		var text := Label3D.new()
		text.text = str(targets[i][1])
		text.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		text.no_depth_test = true
		text.fixed_size = true
		text.pixel_size = 0.0011
		text.font_size = 34
		text.outline_size = 10
		text.position = at.origin + Vector3.UP * 1.5
		add_child(text)
		_labels.append(text)
	var frames := MultiMeshInstance3D.new()
	frames.multimesh = mm
	frames.material_override = _material
	frames.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(frames)


func _process(delta: float) -> void:
	_left -= delta
	if _left <= 0.0:
		set_process(false)
		queue_free()
		return
	var fade := clampf(_left / FADE_S, 0.0, 1.0)
	_material.albedo_color.a = TINT.a * fade * (0.72 + 0.28 * sin(_left * 5.0))
	if fade < 1.0:
		for l: Label3D in _labels:
			l.modulate.a = fade
			l.outline_modulate.a = fade


## Corner brackets of the frame, merged into one mesh.
static func _outline() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c := FRAME.get_center()
	var half := FRAME.size * 0.5
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				var corner := c + half * Vector3(sx, sy, sz)
				for axis in 3:
					var size := Vector3.ONE * EDGE
					size[axis] = 0.34
					var at := corner
					at[axis] -= [sx, sy, sz][axis] * (0.17 - EDGE * 0.5)
					var box := BoxMesh.new()
					box.size = size
					st.append_from(box, 0, Transform3D(Basis(), at))
	return st.commit()


static func clear_cache() -> void:
	_mesh = null
