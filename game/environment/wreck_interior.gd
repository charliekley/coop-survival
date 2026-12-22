class_name WreckInterior
extends Node3D
## The connected interior inside the crash-site hull section: a torn airlock, a corridor, crew quarters, a
## galley and the suit stores behind a sealed hatch. Model and solids: tools/blender/wreck_interior.py
## (same frame: X towards the tear, Z along the hull, origin on the deck; the numbers below mirror its
## LAYOUT). Built by PoiBuilder on every peer; collision and interactables always, meshes and lights only
## on clients. It holds no state of its own: WreckService decides and calls `apply_state`.

const NODE_NAME: String = "WreckInterior"
const MODEL: String = "res://assets/models/props/wreck_interior.glb"
const SOLIDS := preload("res://game/environment/wreck_solids.gd")
## Deck height above the ground at the crash site. The ramps reach well below it, into the soil.
const DECK_LIFT: float = 0.16
const LAYER_WORLD: int = 1
const LAYER_STRUCTURE: int = 4
const LAYER_INTERACTABLE: int = 8

## Inside faces of the rooms (X, Z rectangles) and the headroom.
const STORES := Rect2(-2.85, 1.05, 3.9, 2.3)
const GALLEY := Rect2(-2.85, 3.45, 3.9, 3.6)
const QUARTERS := Rect2(-2.85, 7.15, 3.9, 4.4)
const CORRIDOR := Rect2(1.15, 1.45, 1.6, 10.15)
const AIRLOCK := Rect2(2.75, 4.35, 1.45, 1.6)
const CEILING: float = 2.45
## Everything inside the outer walls; clearances end there, so building against the hull outside is fine.
const INSIDE := AABB(Vector3(-2.85, -0.1, 1.05), Vector3(5.6, CEILING, 10.55))
## Room kept free around each thing to use (m).
const USE_CLEAR: float = 0.45
## Ways through, as [centre x, centre z, clear width, clear height].
const DOORWAYS: Dictionary = {
	"hatch": [1.1, 2.05, 1.1, 2.12], "galley": [1.1, 5.15, 1.9, 2.12], "quarters": [1.1, 8.45, 1.1, 2.12],
	"airlock": [2.8, 5.15, 1.4, 2.12], "outer": [4.2, 5.15, 1.6, 2.3], "end": [1.95, 11.6, 1.6, 2.45],
}
## Everything a player can use: id -> [centre, size, prompt]. Ids double as the RPC argument.
const TARGETS: Dictionary = {
	"cell": [Vector3(0.95, 1.64, 9.9), Vector3(0.24, 0.5, 0.34), "Take the power cell"],
	"socket": [Vector3(1.22, 1.26, 3.05), Vector3(0.16, 0.56, 0.42), "Seat a power cell"],
	"hatch": [Vector3(1.1, 1.06, 2.05), Vector3(0.1, 2.12, 1.1), "Try the hatch"],
	"quarters": [Vector3(-0.8, 1.0, 7.42), Vector3(0.48, 1.9, 0.5), "Search the locker"],
	"galley": [Vector3(-2.65, 1.8, 5.42), Vector3(0.38, 0.6, 0.7), "Search the cupboard"],
	"stores": [Vector3(-1.4, 0.87, 3.06), Vector3(1.36, 0.95, 0.56), "Search the cabinet"],
}
const CUT_PROMPT: String = "Cut the latch"
const USE_DISTANCE: float = 3.2
## Scan targets: scannable id (also its instance key) -> [centre, size].
const SCANS: Dictionary = {
	"wreck_berths": [Vector3(-2.4, 0.9, 8.35), Vector3(0.96, 1.5, 2.06)],
	"wreck_spill": [Vector3(-0.55, 2.42, 5.25), Vector3(1.5, 0.08, 1.7)],
	"wreck_suits": [Vector3(-1.1, 1.3, 1.22), Vector3(3.5, 1.8, 0.4)],
}
## Searchable -> [mesh, hinge, opened yaw (degrees)].
const DOORS: Dictionary = {
	"quarters": ["DoorQuarters", Vector3(-1.04, 0.0, 7.6), -112.0],
	"galley": ["DoorGalley", Vector3(-2.52, 1.49, 5.06), 105.0],
	"stores": ["DoorStores", Vector3(-2.08, 0.42, 2.85), 100.0],
}
## Ground kept clear of building past the edge of the deck at both ways out (m): the ramp and one step.
const EXIT_CLEAR: float = 1.9
const DOOR_TIME: float = 0.55
## The hatch slides this far into the wall beside it.
const HATCH_TRAVEL: float = 1.07
const HATCH_TIME: float = 1.4
## Lights: no shadows, short reach, gone past LIGHT_FADE metres.
const LAMP_POS := Vector3(0.7, 1.75, 9.8)
const LAMP_COLOR := Color(1.0, 0.8, 0.56)
const LAMP_ENERGY: float = 1.9
const LAMP_RANGE: float = 6.0
const STORES_POS := Vector3(-0.4, 2.1, 2.1)
const STORES_COLOR := Color(0.78, 0.9, 1.0)
const STORES_ENERGY: float = 1.7
const STORES_RANGE: float = 5.0
const STRIP_POS := Vector3(1.5, 2.05, 4.9)
const STRIP_ENERGY: float = 1.5
const STRIP_RANGE: float = 6.0
const LIGHT_FADE: float = 26.0
## Furniture and small parts stop drawing past this distance, the structure past SHELL_RANGE.
const FITTINGS_RANGE: float = 30.0
const SHELL_RANGE: float = 90.0
const RANGE_MARGIN: float = 3.0
## Walls of the shadow stand-in are this thin, well inside the drawn walls, so those never shade themselves.
const PROXY_WALL: float = 0.02
const WALL_MAX: float = 0.1
## Circle (local x, z, radius) around the rooms and both ramps where no resource node or grass may sit.
const KEEPOUT := Vector3(0.6, 6.8, 7.0)

var visuals: bool = false
## target id -> its StaticBody3D / Interactable.
var bodies: Dictionary = {}
var targets: Dictionary = {}

var _doors: Dictionary = {}
var _hatch: MeshInstance3D
var _cell: MeshInstance3D
var _seated: MeshInstance3D
var _lamp: OmniLight3D
var _stores_light: OmniLight3D
var _tween: Tween
var _open: bool = false


## World frame of the interior: level, on the ground, turned with the hull section around it.
static func frame(env: GameEnvironment) -> Transform3D:
	var crash := env.get_poi("crash_site")
	return Transform3D(Basis(Vector3.UP, deg_to_rad(PoiBuilder.HULL_YAW_DEG)),
		Vector3(crash.x + PoiBuilder.HULL_OFFSET.x, crash.y + DECK_LIFT, crash.z + PoiBuilder.HULL_OFFSET.z))


## Zone (x, z, radius) for NodePlacer.push_out_of: ore and scrap move to the outside of the hull.
static func node_keepout(env: GameEnvironment) -> Vector3:
	var at := frame(env) * Vector3(KEEPOUT.x, 0.0, KEEPOUT.y)
	return Vector3(at.x, at.z, KEEPOUT.z)


static func in_rooms(local: Vector3) -> bool:
	if local.y < -0.3 or local.y > CEILING:
		return false
	var at := Vector2(local.x, local.z)
	return STORES.has_point(at) or GALLEY.has_point(at) or QUARTERS.has_point(at)


## True where a build piece would block a way through the wreck or something to use in it.
static func blocks_way(xf: Transform3D, bounds: AABB) -> bool:
	var walk := AABB(Vector3(CORRIDOR.position.x - 0.8, -0.1, CORRIDOR.position.y), Vector3(CORRIDOR.size.x + 0.8, CEILING, CORRIDOR.size.y + EXIT_CLEAR))
	var entry := AABB(Vector3(AIRLOCK.position.x, -0.1, AIRLOCK.position.y), Vector3(AIRLOCK.size.x + EXIT_CLEAR, CEILING, AIRLOCK.size.y))
	if bounds.intersects(xf * walk) and _touches(xf, walk, bounds):
		return true
	if bounds.intersects(xf * entry) and _touches(xf, entry, bounds):
		return true
	for id: String in TARGETS:
		var box := AABB((TARGETS[id][0] as Vector3) - (TARGETS[id][1] as Vector3) * 0.5, TARGETS[id][1])
		if _touches(xf, box.grow(USE_CLEAR).intersection(INSIDE), bounds):
			return true
	return false


## Separating axes of a yaw-turned box against a world box (both upright).
static func _touches(xf: Transform3D, local: AABB, bounds: AABB) -> bool:
	return bounds.intersects(xf * local) and (xf.affine_inverse() * bounds).intersects(local)


func build(p_visuals: bool) -> void:
	visuals = p_visuals
	name = NODE_NAME
	_build_solids()
	for id: String in TARGETS:
		_build_target(id)
	for id: String in SCANS:
		var body := _box_body("Scan_" + id, SCANS[id][0], SCANS[id][1], LAYER_INTERACTABLE)
		ScanProps.add_scan_target(body, id, id, ScanProps.SCAN_INTERACT_DISTANCE)
	if visuals:
		_build_visuals()


func _build_solids() -> void:
	var body := StaticBody3D.new()
	body.name = "Solids"
	body.collision_layer = LAYER_WORLD
	body.collision_mask = 0
	body.set_meta("surface", "metal")
	add_child(body)
	for row: Array in SOLIDS.BOXES:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(row[3], row[4], row[5])
		cs.shape = box
		cs.transform = solid_transform(row)
		body.add_child(cs)


static func solid_transform(row: Array) -> Transform3D:
	return Transform3D(Basis.from_euler(Vector3(row[6], row[7], row[8])), Vector3(row[0], row[1], row[2]))


func _box_body(body_name: String, center: Vector3, size: Vector3, layer: int) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = body_name
	body.collision_layer = layer
	body.collision_mask = 0
	body.position = center
	var cs := CollisionShape3D.new()
	cs.name = "Shape"
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	body.add_child(cs)
	add_child(body)
	return body


func _build_target(id: String) -> void:
	var spec: Array = TARGETS[id]
	var solid := id == "hatch"
	var body := _box_body("Use_" + id, spec[0], spec[1], LAYER_INTERACTABLE | (LAYER_STRUCTURE if solid else 0))
	var inter: Interactable = WreckLatch.new() if solid else Interactable.new()
	inter.name = "Interactable"
	inter.prompt = spec[2]
	inter.target_id = id
	inter.max_distance = USE_DISTANCE
	body.add_child(inter)
	bodies[id] = body
	targets[id] = inter


# --- state -------------------------------------------------------------------------------------------

## Shows the shared state (WreckService). `animate` plays the hatch and doors, else they jump.
func apply_state(cell_taken: bool, open: bool, powered: bool, searched: Array, animate: bool) -> void:
	_enable("cell", not cell_taken)
	_enable("socket", not open)
	_enable("hatch", not open)
	var opening := open and not _open
	_open = open
	for id: String in DOORS:
		if (targets[id] as Interactable).prompt != "" and searched.has(id):
			_enable(id, false)
			_swing(id, animate)
		elif not searched.has(id):
			_enable(id, true)
			if _doors.has(id):
				(_doors[id] as Node3D).rotation.y = 0.0
	if not visuals:
		return
	_cell.visible = not cell_taken
	_lamp.visible = not cell_taken
	_seated.visible = powered
	_stores_light.visible = powered
	var z := HATCH_TRAVEL if open else 0.0
	if _tween != null and _tween.is_valid():
		_tween.kill()
	if opening and animate and is_inside_tree():
		Sfx.play_3d(self, "door", to_global(TARGETS["hatch"][0]))
		_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_tween.tween_property(_hatch, "position:z", z, HATCH_TIME)
	else:
		_hatch.position.z = z


func _enable(id: String, on: bool) -> void:
	var inter := targets[id] as Interactable
	inter.prompt = str(TARGETS[id][2]) if on else ""
	((bodies[id] as Node).get_node("Shape") as CollisionShape3D).set_deferred("disabled", not on)


func _swing(id: String, animate: bool) -> void:
	var door: Node3D = _doors.get(id)
	if door == null:
		return
	var yaw := deg_to_rad(float(DOORS[id][2]))
	if animate and door.is_inside_tree():
		Sfx.play_3d(self, "gather_metal", door.global_position)
		door.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).tween_property(door, "rotation:y", yaw, DOOR_TIME)
	else:
		door.rotation.y = yaw


# --- client look ---------------------------------------------------------------------------------------

func _build_visuals() -> void:
	var meshes := PropModel.load_meshes(MODEL)
	_draw(meshes, "Shell", Vector3.ZERO, SHELL_RANGE)
	_draw(meshes, "Fittings", Vector3.ZERO, FITTINGS_RANGE)
	_hatch = _draw(meshes, "Hatch", Vector3.ZERO, SHELL_RANGE)
	_cell = _draw(meshes, "Cell", Vector3.ZERO, FITTINGS_RANGE)
	# The same cell, laid into the socket by the hatch once somebody seats one.
	_seated = _draw(meshes, "Cell", Vector3.ZERO, FITTINGS_RANGE)
	_seated.name = "SeatedCell"
	_seated.transform = Transform3D(Basis(Vector3.BACK, PI / 2.0), Vector3(1.24, 1.18, 3.05)) * Transform3D(Basis.IDENTITY, -Vector3(0.955, 1.64, 9.9))
	_seated.visible = false
	for id: String in DOORS:
		_doors[id] = _draw(meshes, DOORS[id][0], DOORS[id][1], FITTINGS_RANGE)
	_shadow_proxy()
	_lamp = _light("Lamp", LAMP_POS, LAMP_COLOR, LAMP_ENERGY, LAMP_RANGE)
	_stores_light = _light("StoresLight", STORES_POS, STORES_COLOR, STORES_ENERGY, STORES_RANGE)
	_stores_light.visible = false
	_light("Strip", STRIP_POS, LAMP_COLOR, STRIP_ENERGY, STRIP_RANGE)


func _draw(meshes: Dictionary, mesh_name: String, at: Vector3, reach: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = mesh_name
	mi.mesh = meshes.get(mesh_name)
	if mi.mesh == null:
		push_warning("WreckInterior: no mesh '%s' in %s" % [mesh_name, MODEL])
	mi.material_override = PropModel.material(0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = at
	mi.visibility_range_end = reach
	mi.visibility_range_end_margin = RANGE_MARGIN
	add_child(mi)
	return mi


## The solids stand in for the detailed model in the shadow maps: a few hundred triangles instead of 22k.
func _shadow_proxy() -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row: Array in SOLIDS.BOXES:
		var box := BoxMesh.new()
		box.size = Vector3(PROXY_WALL if row[3] < WALL_MAX else row[3], row[4], PROXY_WALL if row[5] < WALL_MAX else row[5])
		tool.append_from(box, 0, solid_transform(row))
	var mi := MeshInstance3D.new()
	mi.name = "ShadowProxy"
	mi.mesh = tool.commit()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	mi.visibility_range_end = SHELL_RANGE
	add_child(mi)


func _light(light_name: String, at: Vector3, color: Color, energy: float, reach: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.name = light_name
	l.position = at
	l.light_color = color
	l.light_energy = energy
	l.omni_range = reach
	l.shadow_enabled = false
	l.light_specular = 0.2
	l.distance_fade_enabled = true
	l.distance_fade_begin = LIGHT_FADE
	l.distance_fade_length = LIGHT_FADE * 0.3
	add_child(l)
	return l


## The sealed hatch: offers the cut only to someone holding a tool that can do it.
class WreckLatch extends Interactable:
	func get_use_prompt(_player: Player, item_id: String) -> String:
		return CUT_PROMPT if prompt != "" and WreckService.can_cut(item_id) else ""
