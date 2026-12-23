class_name VehicleProbe
extends RefCounted
## Everything a vehicle asks the physics world: ground heights under the wheels, hull sweeps and free-space
## tests. Bodies of another session in the same process (tests) are recognised and ignored.

const MASK_WORLD := 1
const MASK_PLAYER := 2
const MASK_STRUCTURE := 4
## Creatures, and the invisible walls at the edge of the map (EdgeGuard) which share their layer.
const MASK_CREATURE := 16
const MASK_GROUND := MASK_WORLD | MASK_STRUCTURE
const MASK_HULL := MASK_WORLD | MASK_STRUCTURE | MASK_PLAYER | MASK_CREATURE
const MASK_SOLID := MASK_WORLD | MASK_STRUCTURE
const RAY_DEPTH := 3.0
const MAX_TRIES := 6
const MIN_CAST := 0.12
## The collision surface may differ this much from the bilinear grid height.
const GRID_SLACK := 0.4
const PLAYER_RADIUS := 0.4
const PLAYER_HEIGHT := 1.8

var world: World
var body: CollisionObject3D
var half_map: float = 320.0

var _heights: PackedFloat32Array
var _grid: int = 0
var _cell: float = 2.0
var _terrain: RID
var _exclude: Array[RID] = []
var _ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
var _hull: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
var _box: BoxShape3D = BoxShape3D.new()
var _stand: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
## Creature bodies being pushed past: RID -> simulated seconds left.
var _passing: Dictionary = {}


func _init(p_world: World, p_body: CollisionObject3D, tuning: VehicleTuning) -> void:
	world = p_world
	body = p_body
	_ray.collision_mask = MASK_GROUND
	_box.size = tuning.hull_size
	_hull.shape = _box
	_hull.collision_mask = MASK_HULL
	var capsule := CapsuleShape3D.new()
	capsule.radius = PLAYER_RADIUS
	capsule.height = PLAYER_HEIGHT
	_stand.shape = capsule
	_stand.collision_mask = MASK_SOLID | MASK_CREATURE
	if world != null and world.environment != null:
		_heights = world.environment.get_height_grid()
		if world.environment.config != null:
			_cell = world.environment.config.cell_size
			half_map = world.environment.config.world_size * 0.5
		_grid = roundi(sqrt(float(_heights.size())))
		var terrain := world.environment.find_child("TerrainBody", true, false) as CollisionObject3D
		if terrain != null:
			_terrain = terrain.get_rid()
	if body != null:
		_exclude.append(body.get_rid())
	_apply_exclude()


func _apply_exclude() -> void:
	_ray.exclude = _exclude
	_stand.exclude = _exclude
	var list := _exclude.duplicate()
	if _terrain.is_valid():
		list.append(_terrain)
	for rid: RID in _passing:
		list.append(rid)
	_hull.exclude = list


func _space() -> PhysicsDirectSpaceState3D:
	return world.get_world_3d().direct_space_state


## Bodies of a second session sharing this physics space.
func _is_foreign(node: Object) -> bool:
	return node is Node and not world.is_ancestor_of(node as Node)


## Height of the terrain grid (what the collision surface is made from).
func terrain_height(x: float, z: float) -> float:
	if _grid < 2:
		return world.get_height(x, z) if world != null else 0.0
	var fx := clampf((x + half_map) / _cell, 0.0, _grid - 1.001)
	var fz := clampf((z + half_map) / _cell, 0.0, _grid - 1.001)
	var xi := int(fx)
	var zi := int(fz)
	var i := zi * _grid + xi
	return lerpf(lerpf(_heights[i], _heights[i + 1], fx - xi), lerpf(_heights[i + _grid], _heights[i + _grid + 1], fx - xi), fz - zi)


## Highest surface a wheel at (x, z) would rest on, looking down from `from_y`.
func ground_at(x: float, z: float, from_y: float) -> float:
	var terrain := terrain_height(x, z)
	_ray.from = Vector3(x, from_y, z)
	_ray.to = Vector3(x, minf(from_y - RAY_DEPTH, terrain - 0.5), z)
	for i in MAX_TRIES:
		var hit := _space().intersect_ray(_ray)
		if hit.is_empty():
			break
		if _is_foreign(hit["collider"]):
			_forget(hit["rid"])
			continue
		return maxf((hit["position"] as Vector3).y, terrain - GRID_SLACK)
	return terrain


func _forget(rid: RID) -> void:
	_exclude.append(rid)
	_apply_exclude()


## Sweeps the hull. {} when free, else {"fraction", "normal", "collider", "rid", "inside"}.
func sweep(at: Transform3D, motion: Vector3) -> Dictionary:
	_hull.transform = at
	for i in MAX_TRIES:
		# Jolt's cast ignores what it already touches, so ask for that first.
		_hull.motion = Vector3.ZERO
		var touching := _space().get_rest_info(_hull)
		if not touching.is_empty():
			var body_hit := instance_from_id(int(touching["collider_id"]))
			if _is_foreign(body_hit):
				_forget(touching["rid"])
				continue
			return {"fraction": 0.0, "normal": touching["normal"], "collider": body_hit, "rid": touching["rid"], "inside": true}
		# Very short casts are unreliable, so look at least MIN_CAST ahead and scale the answer back.
		var length := motion.length()
		var far := motion * maxf(1.0, MIN_CAST / length)
		_hull.motion = far
		var cast := _space().cast_motion(_hull)
		if cast.size() < 2 or cast[0] >= 1.0 or cast[0] * far.length() >= length:
			return {}
		_hull.motion = Vector3.ZERO
		_hull.transform = at.translated(far * cast[1])
		_hull.margin = 0.02
		var rest := _space().get_rest_info(_hull)
		_hull.margin = 0.0
		_hull.transform = at
		var share := cast[0] * far.length() / length
		if rest.is_empty():
			# Touching along an edge the solver cannot describe: stop short of it.
			return {"fraction": share, "normal": -motion.normalized(), "collider": null, "rid": RID(), "inside": false}
		var node := instance_from_id(int(rest["collider_id"]))
		if _is_foreign(node):
			_forget(rest["rid"])
			continue
		return {"fraction": share, "normal": rest["normal"], "collider": node, "rid": rest["rid"], "inside": false}
	return {}


## Whether the hull at `at` overlaps something solid (own terrain never counts).
func hull_blocked(at: Transform3D, mask: int = MASK_HULL) -> bool:
	_hull.transform = at
	_hull.motion = Vector3.ZERO
	_hull.collision_mask = mask
	var blocked := false
	for i in MAX_TRIES:
		var hits := _space().intersect_shape(_hull, 1)
		if hits.is_empty():
			break
		if _is_foreign(hits[0]["collider"]):
			_forget(hits[0]["rid"])
			continue
		blocked = true
		break
	_hull.collision_mask = MASK_HULL
	return blocked


## Let the hull pass one creature for a moment (it is being nudged aside).
func pass_through(rid: RID, seconds: float) -> void:
	_passing[rid] = seconds
	_apply_exclude()


func tick_passing(delta: float) -> void:
	if _passing.is_empty():
		return
	var changed := false
	for rid: RID in _passing.keys():
		_passing[rid] = float(_passing[rid]) - delta
		if float(_passing[rid]) <= 0.0:
			_passing.erase(rid)
			changed = true
	if changed:
		_apply_exclude()


## Room for a standing person with their feet at `feet`. `count_vehicle` also tests the own vehicle.
func can_stand(feet: Vector3, count_vehicle: bool = true) -> bool:
	_stand.transform = Transform3D(Basis.IDENTITY, feet + Vector3.UP * (PLAYER_HEIGHT * 0.5 + 0.06))
	if count_vehicle and body != null:
		var list := _exclude.duplicate()
		list.erase(body.get_rid())
		_stand.exclude = list
	var ok := true
	for i in MAX_TRIES:
		var hits := _space().intersect_shape(_stand, 1)
		if hits.is_empty():
			break
		if _is_foreign(hits[0]["collider"]):
			_forget(hits[0]["rid"])
			if count_vehicle and body != null:
				var again := _exclude.duplicate()
				again.erase(body.get_rid())
				_stand.exclude = again
			continue
		ok = false
		break
	_stand.exclude = _exclude
	return ok


## Nothing solid between two points (the own vehicle does not count).
func clear_line(from: Vector3, to: Vector3) -> bool:
	_ray.from = from
	_ray.to = to
	for i in MAX_TRIES:
		var hit := _space().intersect_ray(_ray)
		if hit.is_empty():
			return true
		if not _is_foreign(hit["collider"]):
			return false
		_forget(hit["rid"])
	return true


func inside_map(pos: Vector3, margin: float) -> bool:
	return pos.is_finite() and absf(pos.x) <= half_map - margin and absf(pos.z) <= half_map - margin
