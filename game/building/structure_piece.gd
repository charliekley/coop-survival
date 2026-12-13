class_name StructurePiece
extends StaticBody3D
## Root of a structural building piece (foundation, floor, wall, door wall, ramp, roof).
## Builds its stylized layered-box visuals and collision from `kind` and BuildConfig, so every
## piece shares the palette in assets/materials/building/building_materials.tres.
##
## Origin conventions (the BuildService snapping relies on them):
##   foundation / floor / roof: origin at the TOP surface centre.
##   wall / door / window wall: origin at the BOTTOM of the wall, centred on the cell edge.
##   ramp:                      origin at the bottom level centre; rises towards local -Z.

enum Kind { FOUNDATION, FLOOR, WALL, DOOR_WALL, RAMP, ROOF, WINDOW_WALL }

const GLASS_COLOR := Color(0.55, 0.85, 0.95, 0.28)
const GLASS_THICKNESS := 0.04
const MULLION := 0.06

@export var kind: Kind = Kind.FOUNDATION

# Collision remains per piece. Only the opaque shell is shared by all instances of this kind.
static var _shells: Dictionary = {}
var _batch: SurfaceTool
var config: BuildConfig
var materials: BuildMaterialSet


func _ready() -> void:
	config = BuildConfig.load_default()
	materials = BuildMaterialSet.load_default()
	if not _shells.has(kind):
		_batch = SurfaceTool.new()
		_batch.begin(Mesh.PRIMITIVE_TRIANGLES)
	build()
	if _batch != null:
		var finish := ShaderMaterial.new()
		finish.shader = preload("res://game/building/hull.gdshader")
		_batch.set_material(finish)
		_batch.index()
		_shells[kind] = _batch.commit()
		_batch = null
	var shell := MeshInstance3D.new()
	shell.name = "Hull"
	shell.mesh = _shells[kind]
	add_child(shell)


## Local-space bounds of the piece (used for overlap queries before it exists).
func get_local_bounds() -> AABB:
	var c := BuildConfig.load_default()
	var g := c.grid_size
	match kind:
		Kind.FOUNDATION:
			return AABB(Vector3(-g / 2.0, -c.foundation_thickness, -g / 2.0), Vector3(g, c.foundation_thickness, g))
		Kind.FLOOR:
			return AABB(Vector3(-g / 2.0, -c.floor_thickness, -g / 2.0), Vector3(g, c.floor_thickness, g))
		Kind.ROOF:
			return AABB(Vector3(-g / 2.0, -c.roof_thickness, -g / 2.0), Vector3(g, c.roof_thickness, g))
		Kind.RAMP:
			return AABB(Vector3(-g / 2.0, 0.0, -g / 2.0), Vector3(g, c.level_height, g))
		_:
			return AABB(Vector3(-g / 2.0, 0.0, -c.wall_thickness / 2.0), Vector3(g, c.level_height, c.wall_thickness))


func build() -> void:
	match kind:
		Kind.FOUNDATION:
			_build_foundation()
		Kind.FLOOR:
			_build_deck(config.floor_thickness, false)
		Kind.ROOF:
			_build_deck(config.roof_thickness, true)
		Kind.WALL:
			_build_wall()
		Kind.DOOR_WALL:
			_build_door_wall()
		Kind.WINDOW_WALL:
			_build_window_wall()
		Kind.RAMP:
			_build_ramp()


# --- Pieces ----------------------------------------------------------------------------------------

func _build_foundation() -> void:
	var g := config.grid_size
	var t := config.foundation_thickness
	_collider(Vector3(0, -t / 2.0, 0), Vector3(g, t, g))
	_box(Vector3(0, -t / 2.0 - 0.05, 0), Vector3(g, t - 0.1, g), materials.trim)
	_box(Vector3(0, -0.02, 0), Vector3(g - 0.2, 0.06, g - 0.2), materials.panel)
	_box(Vector3(0, -0.15, 0), Vector3(g + 0.02, 0.06, g + 0.02), materials.accent)
	_box(Vector3(0, -t - config.foundation_skirt_depth / 2.0 + 0.1, 0),
		Vector3(g - 0.3, config.foundation_skirt_depth, g - 0.3), materials.dark)


func _build_deck(t: float, accent_edges: bool) -> void:
	var g := config.grid_size
	_collider(Vector3(0, -t / 2.0, 0), Vector3(g, t, g))
	_box(Vector3(0, -t / 2.0, 0), Vector3(g, t, g), materials.trim)
	_box(Vector3(0, -0.01, 0), Vector3(g - 0.3, 0.04, g - 0.3), materials.panel)
	var strip := 0.06
	for side: float in [-1.0, 1.0]:
		_box(Vector3(0, -t * 0.5, side * (g / 2.0 + 0.005)), Vector3(g, strip, 0.04), materials.accent)
		if accent_edges:
			_box(Vector3(side * (g / 2.0 + 0.005), -t * 0.5, 0), Vector3(0.04, strip, g), materials.accent)


func _build_wall() -> void:
	var g := config.grid_size
	var h := config.level_height
	var th := config.wall_thickness
	_collider(Vector3(0, h / 2.0, 0), Vector3(g, h, th))
	_wall_visual(-g / 2.0, g / 2.0, 0.0, h, th)
	_wall_trim(g, h, th)


func _build_door_wall() -> void:
	var g := config.grid_size
	var h := config.level_height
	var th := config.wall_thickness
	var dw := config.door_width
	var dh := config.door_height
	var side_w := (g - dw) / 2.0
	for s: float in [-1.0, 1.0]:
		var cx := s * (dw / 2.0 + side_w / 2.0)
		_collider(Vector3(cx, h / 2.0, 0), Vector3(side_w, h, th))
	_collider(Vector3(0, dh + (h - dh) / 2.0, 0), Vector3(dw, h - dh, th))
	_wall_visual(-g / 2.0, -dw / 2.0, 0.0, h, th)
	_wall_visual(dw / 2.0, g / 2.0, 0.0, h, th)
	_wall_visual(-dw / 2.0, dw / 2.0, dh, h, th)
	_wall_trim(g, h, th)
	# Orange door frame around the opening.
	var f := 0.08
	for s: float in [-1.0, 1.0]:
		_box(Vector3(s * (dw / 2.0 + f / 2.0), dh / 2.0, 0), Vector3(f, dh, th + 0.02), materials.accent)
	_box(Vector3(0, dh + f / 2.0, 0), Vector3(dw + f * 2.0, f, th + 0.02), materials.accent)


## Solid like a wall (glass blocks players and creatures) with a glazed opening.
func _build_window_wall() -> void:
	var g := config.grid_size
	var h := config.level_height
	var th := config.wall_thickness
	var ww := config.window_width
	var y0 := config.window_sill_height
	var y1 := config.window_top_height
	_collider(Vector3(0, h / 2.0, 0), Vector3(g, h, th))
	_wall_visual(-g / 2.0, -ww / 2.0, 0.0, h, th)
	_wall_visual(ww / 2.0, g / 2.0, 0.0, h, th)
	_wall_visual(-ww / 2.0, ww / 2.0, 0.0, y0, th)
	_wall_visual(-ww / 2.0, ww / 2.0, y1, h, th)
	_wall_trim(g, h, th)
	_box(Vector3(0, (y0 + y1) / 2.0, 0), Vector3(ww, y1 - y0, GLASS_THICKNESS), glass_material())
	_box(Vector3(0, (y0 + y1) / 2.0, 0), Vector3(MULLION, y1 - y0, th - 0.06), materials.trim)
	for y: float in [y0, y1]:
		_box(Vector3(0, y, 0), Vector3(ww + MULLION * 2.0, MULLION, th + 0.02), materials.accent)


static func glass_material() -> StandardMaterial3D:
	var glass := StandardMaterial3D.new()
	glass.albedo_color = GLASS_COLOR
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.05
	glass.metallic = 0.3
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	return glass


func _build_ramp() -> void:
	var g := config.grid_size
	var h := config.level_height
	var t := config.ramp_thickness
	var len := sqrt(g * g + h * h)
	var angle := atan2(h, g)
	var rot := Basis(Vector3.RIGHT, angle)
	var normal := rot * Vector3.UP
	var center := Vector3(0, h / 2.0, 0) - normal * (t / 2.0)
	_collider(center, Vector3(g, t, len), rot)
	_box(center, Vector3(g, t, len), materials.trim, rot)
	_box(center + normal * (t / 2.0 + 0.005), Vector3(g - 0.4, 0.02, len - 0.1), materials.panel, rot)
	for s: float in [-1.0, 1.0]:
		_box(center + normal * (t / 2.0) + Vector3(s * (g / 2.0 - 0.05), 0, 0),
			Vector3(0.1, 0.12, len), materials.accent, rot)


# --- Helpers ---------------------------------------------------------------------------------------

## Panelled wall segment between x0..x1 and y0..y1.
func _wall_visual(x0: float, x1: float, y0: float, y1: float, th: float) -> void:
	var w := x1 - x0
	_box(Vector3((x0 + x1) / 2.0, (y0 + y1) / 2.0, 0), Vector3(w, y1 - y0, th - 0.05), materials.panel)
	var seams := int(floor(w / 1.0))
	for i in range(1, seams):
		_box(Vector3(x0 + w * float(i) / float(seams), (y0 + y1) / 2.0, 0),
			Vector3(0.03, y1 - y0 - 0.2, th - 0.02), materials.trim)


func _wall_trim(g: float, h: float, th: float) -> void:
	for side: float in [-1.0, 1.0]:
		var x := side * (g * 0.5 - 0.095)
		_box(Vector3(x, h * 0.5, 0), Vector3(0.19, h, th + 0.06), materials.trim)
		_box(Vector3(x, h - 0.46, 0), Vector3(0.055, 0.44, th + 0.075), materials.accent)
	_box(Vector3(0, 0.15, 0), Vector3(g, 0.3, th), materials.trim)
	_box(Vector3(0, h - 0.075, 0), Vector3(g, 0.15, th), materials.trim)
	_box(Vector3(0, 0.45, 0), Vector3(g, 0.07, th + 0.02), materials.accent)


func _box(center: Vector3, size: Vector3, mat: Material, basis: Basis = Basis.IDENTITY, parent: Node3D = null) -> MeshInstance3D:
	if parent == null and mat in [materials.panel, materials.trim, materials.dark, materials.accent]:
		if _batch != null:
			var block := BoxMesh.new()
			block.size = size
			var data := block.get_mesh_arrays()
			var color := (mat as StandardMaterial3D).albedo_color.srgb_to_linear()
			color.a = 1.0 if mat == materials.accent else 0.0
			for i: int in data[Mesh.ARRAY_INDEX]:
				var normal: Vector3 = data[Mesh.ARRAY_NORMAL][i]
				var point: Vector3 = data[Mesh.ARRAY_VERTEX][i]
				var local := point + basis.inverse() * center
				var uv := Vector2(local.x, local.z) if absf(normal.y) > 0.5 else Vector2(local.x if absf(normal.z) > 0.5 else local.z, local.y)
				_batch.set_color(color)
				_batch.set_normal(basis * normal)
				_batch.set_uv(uv)
				_batch.add_vertex(center + basis * point)
		return null
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = Transform3D(basis, center)
	(parent if parent else self).add_child(mi)
	return mi


func _collider(center: Vector3, size: Vector3, basis: Basis = Basis.IDENTITY, parent: Node3D = null) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.transform = Transform3D(basis, center)
	(parent if parent else self).add_child(cs)
	return cs
