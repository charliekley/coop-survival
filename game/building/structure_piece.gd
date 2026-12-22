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
## `angled` pieces keep the same origins. A tile becomes the half with its right angle at local (-X, -Z);
## an edge piece (wall, door, window, railing) spans the cell's diagonal instead of its edge.

enum Kind { FOUNDATION, FLOOR, WALL, DOOR_WALL, RAMP, ROOF, WINDOW_WALL, PANORAMA, SKYLIGHT, RAILING, PARTITION, PARTITION_DOOR, DIVIDER }
const TILE_KINDS: Array[Kind] = [Kind.FOUNDATION, Kind.FLOOR, Kind.ROOF, Kind.SKYLIGHT]

const GLASS_COLOR := Color(0.55, 0.85, 0.95, 0.28)
const GLASS_THICKNESS := 0.04
const MULLION := 0.06

@export var kind: Kind = Kind.FOUNDATION
@export var angled: bool = false

# Collision remains per piece. Only the opaque shell is shared by all instances of this kind.
static var _glass: StandardMaterial3D
static var _shells: Dictionary = {}
var _batch: SurfaceTool
var config: BuildConfig
var materials: BuildMaterialSet


func _ready() -> void:
	config = BuildConfig.load_default()
	materials = BuildMaterialSet.load_default()
	var shell_key := int(kind) * 2 + int(angled)
	if not _shells.has(shell_key):
		_batch = SurfaceTool.new()
		_batch.begin(Mesh.PRIMITIVE_TRIANGLES)
	build()
	if _batch != null:
		var finish := ShaderMaterial.new()
		finish.shader = load("res://game/building/hull.gdshader")
		_batch.set_material(finish)
		_batch.index()
		_shells[shell_key] = _batch.commit()
		_batch = null
	var shell := MeshInstance3D.new()
	shell.name = "Hull"
	shell.mesh = _shells[shell_key]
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
		Kind.ROOF, Kind.SKYLIGHT:
			return AABB(Vector3(-g / 2.0, -c.roof_thickness, -g / 2.0), Vector3(g, c.roof_thickness, g))
		Kind.RAMP:
			return AABB(Vector3(-g / 2.0, 0.0, -g / 2.0), Vector3(g, c.level_height, g))
		Kind.RAILING:
			return _edge_bounds(c.edge_span(angled), c.railing_height, c.railing_thickness)
		Kind.PARTITION, Kind.PARTITION_DOOR:
			return _edge_bounds(c.edge_span(angled), c.partition_height, c.partition_thickness)
		Kind.DIVIDER:
			return _edge_bounds(c.edge_span(angled), c.divider_height, c.divider_thickness)
		_:
			return _edge_bounds(c.edge_span(angled), c.level_height, c.wall_thickness)


static func _edge_bounds(length: float, height: float, depth: float) -> AABB:
	return AABB(Vector3(-length / 2.0, 0.0, -depth / 2.0), Vector3(length, height, depth))


## Exact footprint of a triangular tile for overlap queries, shrunk by `margin`. Null when the bounds are exact.
func get_query_shape(margin: float) -> Shape3D:
	if not angled or not kind in TILE_KINDS:
		return null
	var box := get_local_bounds()
	return _prism_shape(half_tile_corners(BuildConfig.load_default().grid_size, margin), box.position.y + margin, box.end.y - margin)


## Corners (local X, Z) of the triangular half tile, every side moved inwards by `inset`: right angle first.
static func half_tile_corners(size: float, inset: float) -> PackedVector2Array:
	var near := -size * 0.5 + inset
	var far := size * 0.5 - inset * (1.0 + sqrt(2.0))
	return PackedVector2Array([Vector2(near, near), Vector2(far, near), Vector2(near, far)])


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
		Kind.PANORAMA, Kind.SKYLIGHT:
			_build_glazing(kind == Kind.SKYLIGHT)
		Kind.RAMP:
			_build_ramp()
		Kind.RAILING:
			_build_railing()
		Kind.PARTITION:
			_build_partition()
		Kind.PARTITION_DOOR:
			_build_partition_door()
		Kind.DIVIDER:
			_build_divider()


# --- Pieces ----------------------------------------------------------------------------------------

func _build_foundation() -> void:
	var g := config.grid_size
	var t := config.foundation_thickness
	if angled:
		_prism_collider(-t, 0.0)
		_prism(0.0, -t, -0.1, materials.trim)
		_prism(0.1, -0.05, 0.01, materials.panel)
		_prism(-0.01, -0.18, -0.12, materials.accent)
		_prism(0.15, 0.1 - t - config.foundation_skirt_depth, 0.1 - t, materials.dark)
		return
	_collider(Vector3(0, -t / 2.0, 0), Vector3(g, t, g))
	_box(Vector3(0, -t / 2.0 - 0.05, 0), Vector3(g, t - 0.1, g), materials.trim)
	_box(Vector3(0, -0.02, 0), Vector3(g - 0.2, 0.06, g - 0.2), materials.panel)
	_box(Vector3(0, -0.15, 0), Vector3(g + 0.02, 0.06, g + 0.02), materials.accent)
	_box(Vector3(0, -t - config.foundation_skirt_depth / 2.0 + 0.1, 0),
		Vector3(g - 0.3, config.foundation_skirt_depth, g - 0.3), materials.dark)


## Called once after placement and on restore. Keep generated feet out of the shared
## shell and out of overlap queries. Flush tiles need no additional surface.
func fit_supports(height_at: Callable) -> void:
	if kind != Kind.FOUNDATION or has_node("Feet"):
		return
	var spots := PackedVector2Array()
	if angled:
		spots = half_tile_corners(config.grid_size, 0.4)
	else:
		var inset := config.grid_size * 0.5 - 0.43
		spots = [Vector2(inset, inset), Vector2(-inset, inset), Vector2(inset, -inset), Vector2(-inset, -inset)]
	var start := config.foundation_thickness + config.foundation_skirt_depth - 0.13
	for corner: Vector2 in spots:
		var anchor := Vector3(corner.x, 0, corner.y)
		var pos := to_global(anchor)
		var depth := pos.y - float(height_at.call(pos.x, pos.z))
		if not is_finite(depth) or depth <= start:
			continue
		if _batch == null:
			_batch = SurfaceTool.new()
			_batch.begin(Mesh.PRIMITIVE_TRIANGLES)
		var length := depth - start
		_box(anchor + Vector3.DOWN * (start + length * 0.5), Vector3(0.24, length + 0.2, 0.24), materials.trim)
		_box(anchor + Vector3.DOWN * (start + length * 0.24), Vector3(0.34, length * 0.48 + 0.05, 0.34), materials.panel)
		_box(anchor + Vector3.DOWN * (start + length * 0.48), Vector3(0.37, 0.08, 0.37), materials.accent)
		_box(anchor + Vector3.DOWN * depth, Vector3(0.57, 0.28, 0.57), materials.dark)
	if _batch != null:
		var feet := MeshInstance3D.new()
		feet.name = "Feet"
		_batch.set_material(($Hull as MeshInstance3D).mesh.surface_get_material(0))
		_batch.index()
		feet.mesh = _batch.commit()
		_batch = null
		add_child(feet)


func _build_deck(t: float, accent_edges: bool) -> void:
	var g := config.grid_size
	if angled:
		_prism_collider(-t, 0.0)
		_prism(0.0, -t, 0.0, materials.trim)
		_prism(0.15, -0.03, 0.01, materials.panel)
		_prism(0.15, -t - 0.01, 0.03 - t, materials.panel)
		_prism(-0.02, -t * 0.5 - 0.03, -t * 0.5 + 0.03, materials.accent)
		return
	_collider(Vector3(0, -t / 2.0, 0), Vector3(g, t, g))
	_box(Vector3(0, -t / 2.0, 0), Vector3(g, t, g), materials.trim)
	_box(Vector3(0, -0.01, 0), Vector3(g - 0.3, 0.04, g - 0.3), materials.panel)
	_box(Vector3(0, 0.01 - t, 0), Vector3(g - 0.3, 0.04, g - 0.3), materials.panel)
	var strip := 0.06
	for side: float in [-1.0, 1.0]:
		_box(Vector3(0, -t * 0.5, side * (g / 2.0 + 0.005)), Vector3(g, strip, 0.04), materials.accent)
		if accent_edges:
			_box(Vector3(side * (g / 2.0 + 0.005), -t * 0.5, 0), Vector3(0.04, strip, g), materials.accent)


func _build_wall() -> void:
	var g := config.edge_span(angled)
	var h := _wall_top()
	var th := config.wall_thickness
	_collider(Vector3(0, h / 2.0, 0), Vector3(g, h, th))
	_wall_visual(-g / 2.0, g / 2.0, 0.0, h, th)
	_wall_trim(g, h, th)


func _build_door_wall() -> void:
	var g := config.edge_span(angled)
	var h := _wall_top()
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
	_wall_trim(g, h, th, dw)
	# Orange door frame around the opening.
	var f := 0.08
	for s: float in [-1.0, 1.0]:
		_box(Vector3(s * (dw / 2.0 + f / 2.0), dh / 2.0, 0), Vector3(f, dh, th + 0.02), materials.accent)
	_box(Vector3(0, dh + f / 2.0, 0), Vector3(dw + f * 2.0, f, th + 0.02), materials.accent)


## Solid like a wall (glass blocks players and creatures) with a glazed opening.
func _build_window_wall() -> void:
	var g := config.edge_span(angled)
	var h := _wall_top()
	var th := config.wall_thickness
	var ww := config.window_width * g / config.grid_size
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


## Both pieces share one outer frame design in pane coordinates.
func _build_glazing(horizontal: bool) -> void:
	var width := config.grid_size
	var height := width if horizontal else config.level_height
	var depth := config.roof_thickness if horizontal else config.wall_thickness
	var mid := Vector3.DOWN * depth * 0.5 if horizontal else Vector3.UP * height * 0.5
	var rot := Basis(Vector3.RIGHT, -PI * 0.5) if horizontal else Basis.IDENTITY
	var rail := 0.14
	_collider(mid, Vector3(width, height, depth), rot)
	var pane := _box(mid, Vector3(width - rail, height - rail, GLASS_THICKNESS), glass_material(), rot)
	pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for side: float in [-1.0, 1.0]:
		var edge := side * (width - rail) * 0.5
		var rim := side * (height - rail) * 0.5
		_box(mid + rot.x * edge, Vector3(rail, height, depth), materials.trim, rot)
		_box(mid + rot.y * rim, Vector3(width - rail * 2.0, rail, depth), materials.panel, rot)
		for end: float in [-1.0, 1.0]:
			var corner := mid + rot * Vector3(edge, end * (height * 0.5 - 0.29), 0)
			_box(corner, Vector3(rail + 0.016, 0.19, depth + 0.01), materials.accent, rot)
			var brace := mid + rot * Vector3(side * (width * 0.5 - 0.35), end * (height * 0.5 - 0.35), 0)
			_box(brace, Vector3(0.68, 0.085, depth * 0.72), materials.trim, rot * Basis(Vector3.BACK, -side * end * PI * 0.25))


static func glass_material() -> StandardMaterial3D:
	if _glass != null:
		return _glass
	var glass := StandardMaterial3D.new()
	glass.albedo_color = GLASS_COLOR
	glass.emission_enabled = true
	glass.emission = Color("469dbd")
	glass.emission_energy_multiplier = 0.0
	glass.rim_enabled = true
	glass.rim = .4
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.05
	glass.metallic = 0.3
	glass.cull_mode = BaseMaterial3D.CULL_BACK
	_glass = glass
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


## Open guard rail: posts about a metre apart, a broad hand rail and two thin bars.
func _build_railing() -> void:
	var g := config.edge_span(angled)
	var h := config.railing_height
	var th := config.railing_thickness
	_collider(Vector3(0, h / 2.0, 0), Vector3(g, h, th))
	_box(Vector3(0, h - 0.035, 0), Vector3(g, 0.07, th), materials.panel)
	_box(Vector3(0, h - 0.085, 0), Vector3(g - 0.04, 0.03, th * 0.55), materials.trim)
	for y: float in [0.4, 0.68]:
		_box(Vector3(0, y, 0), Vector3(g - 0.04, 0.035, 0.035), materials.dark)
	_box(Vector3(0, 0.07, 0), Vector3(g - 0.04, 0.14, 0.03), materials.trim)
	var bays := maxi(2, roundi(g / 1.1))
	var reach := g - 0.09
	for i in bays + 1:
		var x := -reach / 2.0 + reach * float(i) / float(bays)
		_box(Vector3(x, h * 0.5 - 0.04, 0), Vector3(0.07, h - 0.08, 0.07), materials.trim)
		_box(Vector3(x, 0.025, 0), Vector3(0.09 if i == 0 or i == bays else 0.16, 0.05, th + 0.04), materials.dark)
		_box(Vector3(x, h - 0.16, 0), Vector3(0.078, 0.07, 0.078), materials.accent)


## Thin interior wall. It stops inside the deck above, so it never shows on the storey over it.
func _build_partition() -> void:
	var g := config.edge_span(angled)
	var h := config.partition_height
	_collider(Vector3(0, h / 2.0, 0), Vector3(g, h, config.partition_thickness))
	_partition_visual(-g / 2.0, g / 2.0, 0.0, h)
	_partition_trim(-g / 2.0, g / 2.0)


func _build_partition_door() -> void:
	var g := config.edge_span(angled)
	var h := config.partition_height
	var th := config.partition_thickness
	var dw := config.door_width
	var dh := config.door_height
	var side_w := (g - dw) / 2.0
	for s: float in [-1.0, 1.0]:
		_collider(Vector3(s * (dw + side_w) / 2.0, h / 2.0, 0), Vector3(side_w, h, th))
		_partition_visual(minf(s * dw / 2.0, s * g / 2.0), maxf(s * dw / 2.0, s * g / 2.0), 0.0, h)
		_partition_trim(minf(s * dw / 2.0, s * g / 2.0), maxf(s * dw / 2.0, s * g / 2.0))
		_box(Vector3(s * (dw / 2.0 + 0.05), dh / 2.0, 0), Vector3(0.1, dh, th + 0.06), materials.trim)
		_box(Vector3(s * (dw / 2.0 + 0.05), 1.28, 0), Vector3(0.05, 0.3, th + 0.075), materials.accent)
	_collider(Vector3(0, (dh + h) / 2.0, 0), Vector3(dw, h - dh, th))
	_partition_visual(-dw / 2.0, dw / 2.0, dh, h)
	_box(Vector3(0, dh + 0.05, 0), Vector3(dw + 0.2, 0.1, th + 0.06), materials.trim)


## Half-height divider with a ledge wide enough to read as furniture, not as an unfinished wall.
func _build_divider() -> void:
	var g := config.edge_span(angled)
	var h := config.divider_height
	var th := config.divider_thickness
	_collider(Vector3(0, h / 2.0, 0), Vector3(g, h, th))
	_box(Vector3(0, h / 2.0, 0), Vector3(g, h - 0.02, th - 0.03), materials.panel)
	_box(Vector3(0, 0.09, 0), Vector3(g, 0.18, th + 0.01), materials.dark)
	_box(Vector3(0, h - 0.03, 0), Vector3(g, 0.06, th + 0.1), materials.trim)
	_box(Vector3(0, h - 0.085, 0), Vector3(g, 0.025, th + 0.02), materials.accent)
	for s: float in [-1.0, 1.0]:
		_box(Vector3(s * (g / 2.0 - 0.05), h / 2.0 - 0.02, 0), Vector3(0.1, h - 0.06, th + 0.03), materials.trim)


func _partition_visual(x0: float, x1: float, y0: float, y1: float) -> void:
	var th := config.partition_thickness
	_box(Vector3((x0 + x1) / 2.0, (y0 + y1) / 2.0, 0), Vector3(x1 - x0, y1 - y0, th - 0.02), materials.panel)


func _partition_trim(x0: float, x1: float) -> void:
	var th := config.partition_thickness
	var mid := (x0 + x1) / 2.0
	var w := x1 - x0
	_box(Vector3(mid, 0.07, 0), Vector3(w, 0.14, th + 0.02), materials.dark)
	_box(Vector3(mid, 0.98, 0), Vector3(w, 0.06, th + 0.02), materials.trim)
	_box(Vector3(mid, 1.02, 0), Vector3(w, 0.02, th + 0.026), materials.accent)
	_box(Vector3(mid, config.partition_height - 0.2, 0), Vector3(w, 0.1, th + 0.02), materials.trim)
	var bays := maxi(1, roundi(w / 1.35))
	for i in bays + 1:
		var x := x0 + 0.03 + (w - 0.06) * float(i) / float(bays)
		_box(Vector3(x, config.partition_height / 2.0, 0), Vector3(0.06, config.partition_height, th + 0.015), materials.trim)


## An angled wall crosses decks that may be whole tiles, so it ends just under their top surface.
func _wall_top() -> float:
	return config.level_height - (0.02 if angled else 0.0)


# --- Helpers ---------------------------------------------------------------------------------------

## Panelled wall segment between x0..x1 and y0..y1.
func _wall_visual(x0: float, x1: float, y0: float, y1: float, th: float) -> void:
	var w := x1 - x0
	_box(Vector3((x0 + x1) / 2.0, (y0 + y1) / 2.0, 0), Vector3(w, y1 - y0, th - 0.05), materials.panel)
	var seams := int(floor(w / 1.0))
	for i in range(1, seams):
		_box(Vector3(x0 + w * float(i) / float(seams), (y0 + y1) / 2.0, 0),
			Vector3(0.03, y1 - y0 - 0.2, th - 0.02), materials.trim)


## `opening` leaves the skirting out across a doorway, so nothing lies at shin height when it is open.
func _wall_trim(g: float, h: float, th: float, opening: float = 0.0) -> void:
	var run := (g - opening) * 0.5
	for side: float in [-1.0, 1.0]:
		var x := side * (g * 0.5 - 0.095)
		_box(Vector3(x, h * 0.5, 0), Vector3(0.19, h, th + 0.06), materials.trim)
		_box(Vector3(x, h - 0.46, 0), Vector3(0.055, 0.44, th + 0.075), materials.accent)
		if opening > 0.0:
			_box(Vector3(side * (g - run) * 0.5, 0.15, 0), Vector3(run, 0.3, th), materials.trim)
			_box(Vector3(side * (g - run) * 0.5, 0.45, 0), Vector3(run, 0.07, th + 0.02), materials.accent)
	_box(Vector3(0, h - 0.075, 0), Vector3(g, 0.15, th), materials.trim)
	if opening <= 0.0:
		_box(Vector3(0, 0.15, 0), Vector3(g, 0.3, th), materials.trim)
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


## Triangular slab of the shared shell between y0 and y1 (see half_tile_corners).
func _prism(inset: float, y0: float, y1: float, mat: StandardMaterial3D) -> void:
	if _batch == null:
		return
	var color := mat.albedo_color.srgb_to_linear()
	color.a = 1.0 if mat == materials.accent else 0.0
	var c := half_tile_corners(config.grid_size, inset)
	for face: Array in [[y1, Vector3.UP], [y0, Vector3.DOWN]]:
		var y: float = face[0]
		_tri([Vector3(c[0].x, y, c[0].y), Vector3(c[1].x, y, c[1].y), Vector3(c[2].x, y, c[2].y)], face[1], c, color)
	for i in 3:
		var a := c[i]
		var b := c[(i + 1) % 3]
		var out := Vector3((b - a).y, 0, -(b - a).x).normalized()
		var length := a.distance_to(b)
		var low_a := Vector3(a.x, y0, a.y)
		var low_b := Vector3(b.x, y0, b.y)
		var up := Vector3.UP * (y1 - y0)
		_tri([low_a, low_b, low_b + up], out, [Vector2(0, y0), Vector2(length, y0), Vector2(length, y1)], color)
		_tri([low_a, low_b + up, low_a + up], out, [Vector2(0, y0), Vector2(length, y1), Vector2(0, y1)], color)


## One triangle of the shell, wound to face along `normal`.
func _tri(points: Array[Vector3], normal: Vector3, uvs: PackedVector2Array, color: Color) -> void:
	var order: Array[int] = [0, 1, 2]
	if (points[1] - points[0]).cross(points[2] - points[0]).dot(normal) > 0.0:
		order = [0, 2, 1]
	for i in order:
		_batch.set_color(color)
		_batch.set_normal(normal)
		_batch.set_uv(uvs[i])
		_batch.add_vertex(points[i])


func _prism_collider(y0: float, y1: float) -> void:
	var cs := CollisionShape3D.new()
	cs.shape = _prism_shape(half_tile_corners(config.grid_size, 0.0), y0, y1)
	add_child(cs)


static func _prism_shape(corners: PackedVector2Array, y0: float, y1: float) -> ConvexPolygonShape3D:
	var points := PackedVector3Array()
	for c: Vector2 in corners:
		points.append(Vector3(c.x, y0, c.y))
		points.append(Vector3(c.x, y1, c.y))
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	return shape


func _collider(center: Vector3, size: Vector3, basis: Basis = Basis.IDENTITY, parent: Node3D = null) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.transform = Transform3D(basis, center)
	(parent if parent else self).add_child(cs)
	return cs


## A finish is two RGB hex values and a surface index. Empty restores the factory material.
const FINISH_NAMES := ["Matte", "Satin", "Gloss"]
const FINISH_ROUGHNESS := [0.91, 0.54, 0.23]


static func valid_finish(code: String) -> bool:
	return code.is_empty() or (code.length() == 13 and code.left(12).is_valid_hex_number(false) and code.right(1) in ["0", "1", "2"] and not code.contains("-") and not code.contains("+"))


static func finish_material(code: String) -> ShaderMaterial:
	if code.is_empty() or not valid_finish(code):
		return null
	var mat := ShaderMaterial.new()
	mat.shader = load("res://game/building/hull.gdshader")
	mat.set_shader_parameter("coated", true)
	mat.set_shader_parameter("enamel", Color(code.left(6)))
	mat.set_shader_parameter("stripe", Color(code.substr(6, 6)))
	mat.set_shader_parameter("finish_roughness", FINISH_ROUGHNESS[int(code.right(1))])
	return mat


func apply_finish(mat: ShaderMaterial) -> void:
	for path: String in ["Hull", "Feet"]:
		var part := get_node_or_null(path) as MeshInstance3D
		if part != null:
			part.material_override = mat


static func clear_cache() -> void:
	_shells.clear()
	_glass = null
