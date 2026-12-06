class_name FloraScatter
extends RefCounted
## Deterministic MultiMesh scatter of decorative flora and pebbles, one MultiMesh per
## (grid cell, kind, variant) so visibility ranges cull whole patches. Clients only.

var _instances: Array[MultiMeshInstance3D] = []
var _counts: Array[int] = []
var _ranges: Array[float] = []
var _biome: FastNoiseLite


func build(env: GameEnvironment, parent: Node3D, mats: EnvMaterials) -> void:
	var cfg := env.config
	_biome = FastNoiseLite.new()
	_biome.seed = env.world_seed + 3
	_biome.frequency = cfg.biome_frequency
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
		for cx in cells:
			var x0 := -half + cx * cfg.flora_cell_size
			var z0 := -half + cz * cfg.flora_cell_size
			for spec: FloraSpec in cfg.flora:
				_build_cell(env, holder, mats, spec, meshes[spec.id], cx, cz, x0, z0, grove)


func set_quality(density: float, visibility: float) -> void:
	for i in _instances.size():
		var mmi := _instances[i]
		mmi.multimesh.visible_instance_count = int(ceil(float(_counts[i]) * density))
		mmi.visibility_range_end = _ranges[i] * visibility
		mmi.visible = density > 0.0


func _build_cell(env: GameEnvironment, holder: Node3D, mats: EnvMaterials, spec: FloraSpec, variant_meshes: Array[Mesh], cx: int, cz: int, x0: float, z0: float, grove: Vector3) -> void:
	var cfg := env.config
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([env.world_seed, cx, cz, spec.id])
	var area := cfg.flora_cell_size * cfg.flora_cell_size
	var bd := spec.biome_density
	var max_mod := 2.0 * maxf(1.0, spec.grove_boost) * maxf(maxf(1.0, maxf(bd.x, bd.y)), maxf(bd.z, bd.w))
	var candidates := int(spec.density_per_1000m2 * area / 1000.0 * max_mod)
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
			w *= bd.dot(env.get_biome_weights(x, z))
		if roll > w / max_mod:
			continue
		if not env.is_clear_for_decor(x, z, cfg.clear_margin * 0.25):
			continue
		var h := env.get_height(x, z)
		if h < spec.height_range.x or h > spec.height_range.y:
			continue
		var ny := env.get_normal_y(x, z)
		if ny < spec.min_normal_y:
			continue
		per_variant[v].append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s), Vector3(x, h - 0.03 * s, z)))
	for v in variant_meshes.size():
		var list: Array = per_variant[v]
		if list.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = variant_meshes[v]
		mm.instance_count = list.size()
		for k in list.size():
			mm.set_instance_transform(k, list[k])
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


## Meshes of a Blender flora model, sorted by node name (one per variant).
static func load_model_meshes(path: String) -> Array[Mesh]:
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
			pm = ProcMeshes.rock(seed_value, 0.35, 0.3)
	return pm.to_mesh()
