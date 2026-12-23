class_name RockScatter
extends RefCounted
## Deterministic rock formations (EnvironmentConfig.rocks): boulder fields, outcrops, standing slabs,
## cliff dressing on steep faces, scree at their feet and the odd arch. Same seed => same rocks on every
## peer. Solid kinds get collision everywhere (also headless: players and creatures bump into them);
## decoration-only kinds (scree) are built on clients only. One MultiMesh per (cell, kind, variant) so
## visibility ranges cull whole patches; one StaticBody per (cell, kind) holds the shared shapes.

## Height differences (fraction of the footprint) a LANDMARK rock tolerates under its footprint.
const LANDMARK_FLATNESS: float = 0.35
## Compass directions sampled when looking for the cliff above a scree spot.
const SCREE_DIRECTIONS: int = 8

## (x, z, radius) of every solid rock, for gameplay keep-outs.
var zones: Array[Vector3] = []
## Placed instances per spec id.
var counts: Dictionary = {}

static var _library: Resource
var _cfg: EnvironmentConfig
var _env: GameEnvironment
var _grid: PackedFloat32Array
var _n: int = 0
var _instances: Array[MultiMeshInstance3D] = []
var _inst_counts: Array[int] = []
var _ranges: Array[float] = []
var _shadows: Array[bool] = []
var _detail: Array[bool] = []


## `grid`: TerrainBuilder.heights (slope tests use it instead of re-sampling the height function).
func build(env: GameEnvironment, parent: Node3D, mats: EnvMaterials, grid: PackedFloat32Array) -> void:
	_env = env
	_cfg = env.config
	_grid = grid
	_n = TerrainBuilder.grid_size(_cfg)
	var visual := mats != null and DisplayServer.get_name() != "headless"
	var holder := Node3D.new()
	holder.name = "Rocks"
	parent.add_child(holder)
	for spec: RockSpec in _cfg.rocks:
		counts[spec.id] = 0
		var solid := spec.collision != RockSpec.CollisionKind.NONE
		if not solid and not visual:
			continue
		var meshes := FloraScatter.load_model_meshes(spec.mesh_path)
		if meshes.is_empty():
			push_warning("RockScatter: no meshes in %s" % spec.mesh_path)
			continue
		var shapes: Array[Shape3D] = []
		if solid:
			for m: Mesh in meshes:
				shapes.append(m.create_trimesh_shape() if spec.collision == RockSpec.CollisionKind.TRIMESH else convex_hull(m))
		# cell key -> Array (per variant) of Transform3D
		var cells: Dictionary = {}
		for item: Array in place(spec, meshes.size()):
			var t: Transform3D = item[1]
			var key := Vector2i(floori((t.origin.x + _cfg.world_size * 0.5) / _cfg.rock_cell_size),
					floori((t.origin.z + _cfg.world_size * 0.5) / _cfg.rock_cell_size))
			if not cells.has(key):
				var lists: Array = []
				for v in meshes.size():
					lists.append([])
				cells[key] = lists
			(cells[key][int(item[0])] as Array).append(t)
			counts[spec.id] = int(counts[spec.id]) + 1
			if solid:
				zones.append(Vector3(t.origin.x, t.origin.z, spec.footprint_radius * t.basis.get_scale().x))
		for key: Vector2i in cells:
			var lists: Array = cells[key]
			if solid:
				_add_body(holder, spec, key, lists, shapes)
			if visual:
				for v in lists.size():
					if not (lists[v] as Array).is_empty():
						_add_multimesh(holder, spec, key, v, meshes[v], lists[v], mats)


## Graphics preset: share of decoration rocks drawn, visibility multiplier, shadows, fade fraction.
## Solid rocks are always drawn in full (an invisible collider would be a trap).
func set_quality(detail_density: float, visibility: float, shadows: bool, fade: float) -> void:
	for i in _instances.size():
		var mmi := _instances[i]
		var density := detail_density if _detail[i] else 1.0
		mmi.multimesh.visible_instance_count = int(ceil(float(_inst_counts[i]) * density))
		mmi.visible = density > 0.0
		var end := _ranges[i] * visibility
		mmi.visibility_range_end = end
		mmi.visibility_range_end_margin = end * fade
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF if fade > 0.0 else GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows and _shadows[i] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Every instance of `spec` as [variant, Transform3D]. Pure function of the seed and the terrain.
func place(spec: RockSpec, variants: int) -> Array[Array]:
	var out: Array[Array] = []
	var half := _cfg.world_size * 0.5 - _cfg.rim_margin
	var cells := int(ceil(half * 2.0 / _cfg.rock_cell_size))
	var bd := spec.biome_density
	var max_mod := maxf(maxf(bd.x, bd.y), maxf(bd.z, bd.w))
	if max_mod <= 0.0:
		return out
	var area := _cfg.rock_cell_size * _cfg.rock_cell_size
	var candidates_f := spec.density_per_10k_m2 * area / 10000.0 * max_mod
	for cz in cells:
		for cx in cells:
			var rng := RandomNumberGenerator.new()
			rng.seed = hash([_env.world_seed, _cfg.rock_seed_salt, spec.id, cx, cz])
			var x0 := -half + cx * _cfg.rock_cell_size
			var z0 := -half + cz * _cfg.rock_cell_size
			# Fractional candidate counts become a chance of one more.
			var candidates := int(candidates_f) + (1 if rng.randf() < candidates_f - floorf(candidates_f) else 0)
			for i in candidates:
				var x := x0 + rng.randf() * _cfg.rock_cell_size
				var z := z0 + rng.randf() * _cfg.rock_cell_size
				var roll := rng.randf()
				if absf(x) > half or absf(z) > half:
					continue
				if roll > bd.dot(_env.get_biome_weights(x, z)) / max_mod:
					continue
				_place_candidate(spec, variants, rng, x, z, out)
	return out


func _place_candidate(spec: RockSpec, variants: int, rng: RandomNumberGenerator, x: float, z: float, out: Array[Array]) -> void:
	var smax := spec.scale_range.y
	match spec.placement:
		RockSpec.Placement.CLIFF:
			var ny := grid_normal(x, z)
			if ny.y > spec.max_normal_y or ny.y < spec.min_normal_y:
				return
			var down := Vector2(ny.x, ny.z).normalized()
			var s := rng.randf_range(spec.scale_range.x, spec.scale_range.y)
			if not _env.is_clear_for_decor(x, z, spec.footprint_radius * s + spec.clear_margin):
				return
			# Seat it towards the foot of the face, front (-Z) facing downhill, long side along the contour.
			var foot := Vector2(x, z) + down * spec.footprint_radius * s * 0.5
			var y := minf(_env.get_height(x, z), _env.get_height(foot.x, foot.y))
			var yaw := atan2(-down.x, -down.y)
			out.append([rng.randi() % variants, _xform(spec, rng, Vector3(x, y, z), yaw, s)])
		RockSpec.Placement.SCREE:
			if grid_normal(x, z).y < spec.min_normal_y:
				return
			var found := false
			var away := Vector2.ZERO
			for k in SCREE_DIRECTIONS:
				var a := TAU * k / SCREE_DIRECTIONS
				var d := Vector2(cos(a), sin(a))
				var p := Vector2(x, z) + d * spec.cliff_reach
				if grid_normal(p.x, p.y).y <= spec.max_normal_y and _grid_height(p.x, p.y) > _grid_height(x, z):
					found = true
					away = -d
					break
			if not found:
				return
			_cluster(spec, variants, rng, x, z, atan2(-away.x, -away.y), out)
		_:
			if grid_normal(x, z).y < spec.min_normal_y:
				return
			if not _env.is_clear_for_decor(x, z, spec.cluster_radius + spec.footprint_radius * smax + spec.clear_margin):
				return
			if spec.placement == RockSpec.Placement.LANDMARK and not _is_flat(x, z, spec.footprint_radius * smax):
				return
			_cluster(spec, variants, rng, x, z, rng.randf() * TAU, out)


func _cluster(spec: RockSpec, variants: int, rng: RandomNumberGenerator, x: float, z: float, base_yaw: float, out: Array[Array]) -> void:
	var count := rng.randi_range(spec.cluster_count.x, spec.cluster_count.y)
	for k in count:
		var a := rng.randf() * TAU
		var r := 0.0 if k == 0 else sqrt(rng.randf()) * spec.cluster_radius
		var px := x + cos(a) * r
		var pz := z + sin(a) * r
		var s := rng.randf_range(spec.scale_range.x, spec.scale_range.y)
		# Members shrink towards the edge of the cluster.
		if spec.cluster_radius > 0.0:
			s *= lerpf(1.0, 0.6, r / spec.cluster_radius)
		var yaw := base_yaw + rng.randf_range(-0.6, 0.6) if spec.placement == RockSpec.Placement.SCREE else rng.randf() * TAU
		var v := rng.randi() % variants
		if k > 0 and (grid_normal(px, pz).y < spec.min_normal_y or not _env.is_clear_for_decor(px, pz, spec.footprint_radius * s)):
			continue
		var t := _xform(spec, rng, Vector3(px, _env.get_height(px, pz), pz), yaw, s)
		out.append([v, t])


func _xform(spec: RockSpec, rng: RandomNumberGenerator, ground: Vector3, yaw: float, s: float) -> Transform3D:
	var basis := Basis(Vector3.UP, yaw)
	if spec.max_tilt_deg > 0.0:
		var axis := Vector3(cos(rng.randf() * TAU), 0.0, sin(rng.randf() * TAU)).normalized()
		basis = Basis(axis, deg_to_rad(rng.randf_range(0.0, spec.max_tilt_deg))) * basis
	return Transform3D(basis.scaled(Vector3.ONE * s), ground - Vector3.UP * spec.sink * s)


func _is_flat(x: float, z: float, radius: float) -> bool:
	var lo := INF
	var hi := -INF
	for k in SCREE_DIRECTIONS:
		var a := TAU * k / SCREE_DIRECTIONS
		var h := _grid_height(x + cos(a) * radius, z + sin(a) * radius)
		lo = minf(lo, h)
		hi = maxf(hi, h)
	return hi - lo <= radius * LANDMARK_FLATNESS


## Bilinear height from the terrain grid (matches the collision mesh closely).
func _grid_height(x: float, z: float) -> float:
	var half := _cfg.world_size * 0.5
	var fx := clampf((x + half) / _cfg.cell_size, 0.0, _n - 1.001)
	var fz := clampf((z + half) / _cfg.cell_size, 0.0, _n - 1.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var a := lerpf(_grid[j * _n + i], _grid[j * _n + i + 1], tx)
	var b := lerpf(_grid[(j + 1) * _n + i], _grid[(j + 1) * _n + i + 1], tx)
	return lerpf(a, b, tz)


## Terrain normal from the grid (x/z point downhill; y = 1 on flat ground).
func grid_normal(x: float, z: float) -> Vector3:
	var e := _cfg.cell_size
	var dx := _grid_height(x - e, z) - _grid_height(x + e, z)
	var dz := _grid_height(x, z - e) - _grid_height(x, z + e)
	return Vector3(dx, 2.0 * e, dz).normalized()


func _add_body(holder: Node3D, spec: RockSpec, key: Vector2i, lists: Array, shapes: Array[Shape3D]) -> void:
	var body := StaticBody3D.new()
	body.name = "%s_%d_%d_body" % [spec.id, key.x, key.y]
	body.collision_layer = 1
	body.collision_mask = 0
	holder.add_child(body)
	for v in lists.size():
		for t: Transform3D in lists[v]:
			var cs := CollisionShape3D.new()
			cs.shape = shapes[v]
			cs.transform = t
			body.add_child(cs)


func _add_multimesh(holder: Node3D, spec: RockSpec, key: Vector2i, v: int, mesh: Mesh, list: Array, mats: EnvMaterials) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = list.size()
	for k in list.size():
		var t: Transform3D = list[k]
		mm.set_instance_transform(k, t)
		mm.set_instance_custom_data(k, FloraScatter.pebble_tint(_env.get_biome_blend(t.origin.x, t.origin.z), _cfg.rock_biome_tints))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "%s_%d_%d_%d" % [spec.id, key.x, key.y, v]
	mmi.multimesh = mm
	mmi.material_override = mats.rock_formation
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if spec.cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = spec.visibility_range
	holder.add_child(mmi)
	_instances.append(mmi)
	_inst_counts.append(list.size())
	_ranges.append(spec.visibility_range)
	_shadows.append(spec.cast_shadow)
	_detail.append(spec.collision == RockSpec.CollisionKind.NONE)


## Index by geometry so new models fall back to the original simplifier until rebaked.
static func convex_hull(mesh: Mesh) -> ConvexPolygonShape3D:
	if _library == null:
		_library = load("res://game/environment/rock_hulls.res")
	var hulls: Dictionary = _library.get_meta("hulls")
	var signature := str(hash(mesh.get_faces()))
	if hulls.has(signature):
		return hulls[signature]
	return mesh.create_convex_shape(true, true)


static func clear_cache() -> void:
	_library = null
