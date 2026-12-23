class_name FloraScatter
extends RefCounted
## Deterministic MultiMesh scatter of decorative flora and pebbles, one MultiMesh per
## (grid cell, kind, variant) so visibility ranges cull whole patches. Clients only.

## Procedural pebble size (m) and how lumpy it is.
const PEBBLE_RADIUS: float = 0.35
const PEBBLE_LUMPINESS: float = 0.3

## Name prefix of the simple far meshes in a node model.
const FAR_PREFIX: String = "F"

var _instances: Array[MultiMeshInstance3D] = []
var _counts: Array[int] = []
var _ranges: Array[float] = []
var _shadows: Array[bool] = []
var _biome: FastNoiseLite
var _pebble_bottom: Color = ProcMeshes.ROCK_BOTTOM
var _pebble_top: Color = ProcMeshes.ROCK_TOP
## (x, z, tuft scale) of every plant that wants grass tufts at its base (GrassField / GrassMask).
var base_points: PackedVector3Array = PackedVector3Array()


func build(env: GameEnvironment, parent: Node3D, mats: EnvMaterials) -> void:
	var cfg := env.config
	_biome = FastNoiseLite.new()
	_biome.seed = env.world_seed + 3
	_biome.frequency = cfg.biome_frequency
	_pebble_bottom = cfg.pebble_color_bottom
	_pebble_top = cfg.pebble_color_top
	var meshes: Dictionary = {}
	for spec: FloraSpec in cfg.flora:
		var list: Array[Mesh] = load_model_meshes(spec.mesh_path)
		if list.is_empty():
			for v in spec.variants:
				list.append(_make_mesh(spec, env.world_seed * 31 + v))
		meshes[spec.id] = list
	var holder := Node3D.new()
	holder.name = "Flora"
	parent.add_child(holder)
	var half := cfg.world_size * 0.5 - cfg.rim_margin * 0.5
	var cells := int(ceil(half * 2.0 / cfg.flora_cell_size))
	var grove := env.get_poi("grove")
	for cz in cells:
		env.report_loading(0.66 + 0.13 * cz / cells)
		for cx in cells:
			var x0 := -half + cx * cfg.flora_cell_size
			var z0 := -half + cz * cfg.flora_cell_size
			for spec: FloraSpec in cfg.flora:
				_build_cell(env, holder, mats, spec, meshes[spec.id], cx, cz, x0, z0, grove)


## Graphics preset: share of instances drawn, visibility range multiplier, whether large flora casts
## shadows, and the fraction of the range over which patches dither out (0 = hard cut, cheapest).
func set_quality(density: float, visibility: float, shadows: bool = true, fade: float = 0.0) -> void:
	for i in _instances.size():
		var mmi := _instances[i]
		mmi.multimesh.visible_instance_count = int(ceil(float(_counts[i]) * density))
		var end := _ranges[i] * visibility
		mmi.visibility_range_end = end
		mmi.visibility_range_end_margin = end * fade
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF if fade > 0.0 else GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows and _shadows[i] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visible = density > 0.0


func _build_cell(env: GameEnvironment, holder: Node3D, mats: EnvMaterials, spec: FloraSpec, variant_meshes: Array[Mesh], cx: int, cz: int, x0: float, z0: float, grove: Vector3) -> void:
	var cfg := env.config
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([env.world_seed, cx, cz, spec.id])
	var area := cfg.flora_cell_size * cfg.flora_cell_size
	var bd := spec.biome_density
	var max_mod := 2.0 * maxf(1.0, spec.grove_boost) * maxf(maxf(1.0, maxf(bd.x, bd.y)), maxf(bd.z, bd.w))
	var candidates := int(spec.density_per_1000m2 * area / 1000.0 * max_mod)
	# Separate stream for the grounding jitter, so plant positions stay what they were.
	var ground_rng := RandomNumberGenerator.new()
	ground_rng.seed = hash([env.world_seed, cx, cz, spec.id, "ground"])
	var tufts := spec.base_tuft > 0.0 and not (spec.kind == FloraSpec.Kind.PEBBLE and spec.mesh_path.is_empty())
	var per_variant: Array[Array] = []
	for v in variant_meshes.size():
		per_variant.append([])
	for i in candidates:
		var x := x0 + rng.randf() * cfg.flora_cell_size
		var z := z0 + rng.randf() * cfg.flora_cell_size
		var roll := rng.randf()
		var yaw := rng.randf() * TAU
		var s := rng.randf_range(spec.scale_range.x, spec.scale_range.y)
		var v := rng.randi() % variant_meshes.size()
		var w := 1.0
		var b := (_biome.get_noise_2d(x, z) + 1.0) * 0.5
		if spec.biome_bias > 0.0:
			w = lerpf(1.0, b * 2.0, spec.biome_bias)
		elif spec.biome_bias < 0.0:
			w = lerpf(1.0, (1.0 - b) * 2.0, -spec.biome_bias)
		if spec.grove_boost != 1.0:
			var gd := Vector2(x - grove.x, z - grove.z).length()
			w *= lerpf(spec.grove_boost, 1.0, clampf(gd / cfg.grove_radius, 0.0, 1.0))
		if bd != Vector4.ONE:
			w *= bd.dot(env.get_biome_blend(x, z))
		if roll > w / max_mod:
			continue
		if not env.is_clear_for_decor(x, z, cfg.clear_margin * 0.25, spec.collision_radius <= 0.0):
			continue
		var h := env.get_height(x, z)
		if h < spec.height_range.x or h > spec.height_range.y:
			continue
		var n := ground_normal(env, x, z)
		if n.y < spec.min_normal_y:
			continue
		per_variant[v].append(grounded_transform(spec, n, yaw, s, Vector3(x, h, z), ground_rng))
		if tufts:
			base_points.append(Vector3(x, z, s * spec.base_tuft))
	for v in variant_meshes.size():
		var list: Array = per_variant[v]
		if list.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		var tinted := spec.kind == FloraSpec.Kind.PEBBLE and spec.mesh_path.is_empty() and cfg.pebble_biome_tints.size() >= 4
		mm.use_colors = tinted
		mm.mesh = variant_meshes[v]
		mm.instance_count = list.size()
		for k in list.size():
			var t: Transform3D = list[k]
			mm.set_instance_transform(k, t)
			if tinted:
				mm.set_instance_color(k, pebble_tint(env.get_biome_blend(t.origin.x, t.origin.z), cfg.pebble_biome_tints))
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "%s_%d_%d_%d" % [spec.id, cx, cz, v]
		mmi.multimesh = mm
		mmi.material_override = mats.rock if spec.kind == FloraSpec.Kind.PEBBLE else mats.flora[spec.id]
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if spec.cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = spec.visibility_range
		holder.add_child(mmi)
		if spec.collision_radius > 0.0:
			_add_colliders(mmi, spec, list)
		_instances.append(mmi)
		_counts.append(list.size())
		_ranges.append(spec.visibility_range)
		_shadows.append(spec.cast_shadow)


## Surface normal at x/z by finite differences of get_height (same samples as get_normal_y).
static func ground_normal(env: GameEnvironment, x: float, z: float) -> Vector3:
	var e := 1.0
	var dx := env.get_height(x - e, z) - env.get_height(x + e, z)
	var dz := env.get_height(x, z - e) - env.get_height(x, z + e)
	return Vector3(dx, 2.0 * e, dz).normalized()


## A plant planted on ground with normal `n`: leans part-way with the slope plus a random lean, a random
## height stretch, sunk into the ground far enough that a tilted base has no floating edge.
static func grounded_transform(spec: FloraSpec, n: Vector3, yaw: float, s: float, pos: Vector3, rng: RandomNumberGenerator) -> Transform3D:
	var up := Vector3.UP.lerp(n, spec.tilt_follow).normalized()
	var a := rng.randf() * TAU
	up = up.rotated(Vector3(cos(a), 0.0, sin(a)), deg_to_rad(spec.tilt_jitter_deg) * rng.randf()).normalized()
	var sy := s * (1.0 + rng.randf_range(-spec.height_jitter, spec.height_jitter))
	var basis := Basis(Quaternion(Vector3.UP, up)) * Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(s, sy, s))
	var gap := sin(up.angle_to(n)) * spec.base_radius * s
	return Transform3D(basis, pos + Vector3.DOWN * (spec.sink * s + gap))


## Biome-weighted pebble tint (instance colour, multiplied into the vertex colours by the rock material).
static func pebble_tint(weights: Vector4, tints: PackedColorArray) -> Color:
	var c := tints[0] * weights.x + tints[1] * weights.y + tints[2] * weights.z + tints[3] * weights.w
	var total := maxf(weights.x + weights.y + weights.z + weights.w, 0.0001)
	return Color(c.r / total, c.g / total, c.b / total, 1.0)


## Solid cylinders for big flora (trunks, spires), one static body per patch.
func _add_colliders(parent: Node3D, spec: FloraSpec, transforms: Array) -> void:
	var body := StaticBody3D.new()
	body.name = "Colliders"
	body.collision_layer = 1
	body.collision_mask = 0
	parent.add_child(body)
	for t: Transform3D in transforms:
		var s := t.basis.get_scale().x
		var shape := CylinderShape3D.new()
		shape.radius = spec.collision_radius * s
		shape.height = spec.collision_height * s
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.position = t.origin + Vector3.UP * shape.height * 0.5
		body.add_child(cs)


## Meshes of a Blender flora model whose names start with `prefix`, sorted by name (one per variant).
## Far meshes ("F0", "F1", ...) are only returned when asked for: the count decides what grows where.
static func load_model_meshes(path: String, prefix: String = "") -> Array[Mesh]:
	var out: Array[Mesh] = []
	if path.is_empty() or not ResourceLoader.exists(path):
		return out
	var scene := load(path) as PackedScene
	if scene == null:
		return out
	var root := scene.instantiate()
	var found: Array[Node] = root.find_children("*", "MeshInstance3D", true, false)
	found.sort_custom(func(a: Node, b: Node) -> bool: return str(a.name) < str(b.name))
	for n: Node in found:
		if str(n.name).begins_with(FAR_PREFIX if prefix.is_empty() else prefix) == prefix.is_empty():
			continue
		out.append((n as MeshInstance3D).mesh)
	root.free()
	return out


func _make_mesh(spec: FloraSpec, seed_value: int) -> Mesh:
	var pm: ProcMesh
	match spec.kind:
		FloraSpec.Kind.BULB_TREE:
			pm = ProcMeshes.bulb_tree(seed_value)
		FloraSpec.Kind.RIBBON_GRASS:
			pm = ProcMeshes.grass_tuft(seed_value, 1.1)
		FloraSpec.Kind.MUSHROOM:
			pm = ProcMeshes.mushroom(seed_value)
		FloraSpec.Kind.CORAL_FAN:
			pm = ProcMeshes.coral_fan(1.0)
		FloraSpec.Kind.GLOW_STALK:
			pm = ProcMeshes.glow_stalk(seed_value)
		_:
			pm = ProcMeshes.rock(seed_value, PEBBLE_RADIUS, PEBBLE_LUMPINESS, _pebble_bottom, _pebble_top)
	return pm.to_mesh()
