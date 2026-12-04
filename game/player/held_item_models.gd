class_name HeldItemModels
extends RefCounted
## Procedural models for the item in the player's hand, built from a few primitives in the same
## stylized flat-shaded look as the rest of the game. Pointing along -Z, grip at the origin.
## Tools get a model per `tool_kind`; everything else gets a small generic shape by category.

const METAL := Color(0.62, 0.66, 0.7)
const DARK := Color(0.18, 0.2, 0.24)
const GRIP := Color(0.32, 0.22, 0.16)
## Pickaxe-kind tools from this tier up are powered drills (held like the build tool).
const DRILL_TIER := 2


## Extra first-person tilt per tool: swung tools are held upright, pointing tools aim forward.
static func view_tilt(def: ItemDef) -> Vector3:
	if def != null and def.tool_tier >= DRILL_TIER:
		return Vector3.ZERO
	match def.tool_kind if def != null else "":
		"pickaxe":
			return Vector3(1.15, 0.35, 0.25)
		"knife":
			return Vector3(0.9, 0.3, 0.2)
	return Vector3.ZERO


## First-person scale (the camera is very close to the hand).
static func view_scale(def: ItemDef) -> float:
	return 0.8 if def != null and def.tool_kind == "pickaxe" and def.tool_tier < DRILL_TIER else 1.0


static func build(def: ItemDef) -> Node3D:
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
