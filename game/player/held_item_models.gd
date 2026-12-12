class_name HeldItemModels
extends RefCounted
## Models for the item in the player's hand. Pointing along -Z, grip at the origin, metres.
## Each item uses its Blender model `res://assets/models/items/<id>.glb` (tools/blender/held_items.py) when
## there is one; otherwise a stand-in built from a few primitives: tools get a shape per `tool_kind`,
## everything else a small generic shape by category.

const METAL := Color(0.62, 0.66, 0.7)
const DARK := Color(0.18, 0.2, 0.24)
const GRIP := Color(0.32, 0.22, 0.16)
## Pickaxe-kind tools from this tier up are powered drills (held like the build tool).
const DRILL_TIER := 2
const MODEL_DIR := "res://assets/models/items/%s.glb"
const PICKAXE_TILT := Vector3(1.15, 0.9, 0.3)
const KNIFE_TILT := Vector3(0.9, 0.8, 0.25)
const PICKAXE_VIEW_SCALE := 0.8
const DRILL_VIEW_SCALE := 0.85
## Third-person grip on another player's avatar: swung tools stand up out of the fist (head up,
## leaning forward); everything else points ahead like the first-person view.
const SWUNG_GRIP_TILT := Vector3(1.25, 0.0, 0.0)
## Third-person scale: the chunky suit's gloves would swallow true-size tools at a distance.
const THIRD_PERSON_SCALE := 1.3


## Extra first-person tilt per tool: swung tools are held upright and turned so their side profile
## (pick head, blade) faces the camera; pointing tools aim forward.
static func view_tilt(def: ItemDef) -> Vector3:
	if def != null and def.tool_tier >= DRILL_TIER:
		return Vector3.ZERO
	match def.tool_kind if def != null else "":
		"pickaxe":
			return PICKAXE_TILT
		"knife":
			return KNIFE_TILT
	return Vector3.ZERO


## Third-person tilt of the held model in the avatar's hand socket (see AstronautModel.set_holding).
static func grip_tilt(def: ItemDef) -> Vector3:
	if def == null or def.tool_tier >= DRILL_TIER:
		return Vector3.ZERO
	if def.tool_kind == "pickaxe" or def.tool_kind == "knife":
		return SWUNG_GRIP_TILT
	return Vector3.ZERO


## First-person scale (the camera is very close to the hand).
static func view_scale(def: ItemDef) -> float:
	if def == null or def.tool_kind != "pickaxe":
		return 1.0
	return DRILL_VIEW_SCALE if def.tool_tier >= DRILL_TIER else PICKAXE_VIEW_SCALE


## The held model path of an item ("" when it has no Blender model).
static func model_path(def: ItemDef) -> String:
	if def == null or def.id == "":
		return ""
	var path := MODEL_DIR % def.id
	return path if ResourceLoader.exists(path) else ""


## The model for `def`: its Blender model when there is one, else the primitive stand-in.
static func build(def: ItemDef) -> Node3D:
	var model := _load_model(model_path(def))
	if model == null:
		return build_primitive(def)
	var root := Node3D.new()
	root.name = "HeldModel"
	root.add_child(model)
	return root


## Instantiates an item model scene; null when missing or not a 3D scene.
static func _load_model(path: String) -> Node3D:
	if path.is_empty():
		return null
	var scene := load(path) as PackedScene
	if scene == null:
		return null
	var node := scene.instantiate()
	if not (node is Node3D):
		node.free()
		return null
	node.name = "Model"
	for mi: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node as Node3D


## The primitive stand-in (used when an item has no Blender model).
static func build_primitive(def: ItemDef) -> Node3D:
	var root := Node3D.new()
	root.name = "HeldModel"
	var accent := def.color if def != null else Color(0.8, 0.8, 0.8)
	var kind := def.tool_kind if def != null else ""
	if def != null and def.tool_tier >= DRILL_TIER and kind == "pickaxe":
		kind = "drill"
	match kind:
		"drill":
			_box(root, Vector3(0.07, 0.13, 0.08), Vector3(0, -0.06, 0.0), DARK)
			_box(root, Vector3(0.13, 0.12, 0.24), Vector3(0, 0.03, -0.1), accent)
			_cylinder(root, 0.05, 0.08, Vector3(0, 0.03, -0.26), METAL)
			_cylinder(root, 0.015, 0.16, Vector3(0, 0.03, -0.38), METAL)
		"pickaxe":
			_box(root, Vector3(0.04, 0.04, 0.46), Vector3(0, 0, -0.2), GRIP)
			_box(root, Vector3(0.34, 0.05, 0.06), Vector3(0, 0, -0.42), METAL)
			_box(root, Vector3(0.06, 0.04, 0.04), Vector3(0.19, -0.02, -0.42), accent)
			_box(root, Vector3(0.06, 0.04, 0.04), Vector3(-0.19, -0.02, -0.42), accent)
		"knife":
			_box(root, Vector3(0.035, 0.05, 0.13), Vector3(0, 0, -0.02), GRIP)
			_box(root, Vector3(0.08, 0.06, 0.02), Vector3(0, 0, -0.09), DARK)
			_box(root, Vector3(0.012, 0.05, 0.24), Vector3(0, 0.005, -0.22), accent)
		"scanner":
			_box(root, Vector3(0.06, 0.11, 0.08), Vector3(0, -0.05, 0.0), DARK)
			_box(root, Vector3(0.11, 0.08, 0.22), Vector3(0, 0.02, -0.12), METAL)
			_box(root, Vector3(0.08, 0.05, 0.01), Vector3(0, 0.035, -0.005), accent, true)
			_cylinder(root, 0.035, 0.05, Vector3(0, 0.02, -0.25), accent, true)
		"build_tool":
			_box(root, Vector3(0.06, 0.12, 0.08), Vector3(0, -0.06, 0.0), DARK)
			_box(root, Vector3(0.12, 0.1, 0.26), Vector3(0, 0.02, -0.12), accent)
			_box(root, Vector3(0.05, 0.05, 0.12), Vector3(0, 0.02, -0.3), METAL)
			_cylinder(root, 0.02, 0.03, Vector3(0, 0.02, -0.37), Color(0.4, 1.0, 0.6), true)
		_:
			_generic(root, def, accent)
	return root


static func _generic(root: Node3D, def: ItemDef, accent: Color) -> void:
	var cat := def.category if def != null else ItemDef.Category.RESOURCE
	match cat:
		ItemDef.Category.CONSUMABLE:
			_box(root, Vector3(0.1, 0.05, 0.16), Vector3(0, 0, -0.06), accent)
			_box(root, Vector3(0.102, 0.052, 0.03), Vector3(0, 0, -0.06), DARK)
		ItemDef.Category.EQUIPMENT:
			_cylinder(root, 0.06, 0.2, Vector3(0, 0, -0.08), METAL, false, Vector3(PI * 0.5, 0, 0))
			_cylinder(root, 0.062, 0.04, Vector3(0, 0, -0.08), accent, true, Vector3(PI * 0.5, 0, 0))
		_:
			var m := MeshInstance3D.new()
			var s := SphereMesh.new()
			s.radius = 0.07
			s.height = 0.12
			s.radial_segments = 7
			s.rings = 4
			m.mesh = s
			m.position = Vector3(0, 0, -0.06)
			m.material_override = _mat(accent, false)
			root.add_child(m)


static func _box(root: Node3D, size: Vector3, pos: Vector3, color: Color, glow: bool = false) -> void:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	m.mesh = b
	m.position = pos
	m.material_override = _mat(color, glow)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(m)


static func _cylinder(root: Node3D, radius: float, height: float, pos: Vector3, color: Color,
		glow: bool = false, rot: Vector3 = Vector3(PI * 0.5, 0, 0)) -> void:
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = height
	c.radial_segments = 8
	m.mesh = c
	m.position = pos
	m.rotation = rot
	m.material_override = _mat(color, glow)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(m)


static func _mat(color: Color, glow: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.6
	if glow:
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = 1.5
	return mat
