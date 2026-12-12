class_name VentFields
extends RefCounted
## Thermal vent fields in the badlands: deterministic from the seed (own RNG, so nothing else moves),
## kept clear of POIs, landmarks and routes. `place` is pure data (host and headless runs agree);
## `build_visuals` adds scorched ground, vent mouths with a molten glow and steam plumes on clients.
## No collision and no terrain height change: players can walk in (and get burned, see SurvivalService).

## Field centres and individual vents (on the ground).
var fields: Array[Vector3] = []
var sites: Array[Vector3] = []
var _cfg: VentConfig


func place(env: GameEnvironment, cfg: VentConfig, world_seed: int) -> void:
	_cfg = cfg
	fields.clear()
	sites.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([world_seed, cfg.seed_salt])
	var limit := env.get_world_size() * 0.5 - env.config.rim_margin - cfg.field_radius
	var badlands := BiomeMap.IDS.find("badlands")
	for attempt in cfg.field_attempts:
		if fields.size() >= cfg.field_count:
			break
		var x := rng.randf_range(-limit, limit)
		var z := rng.randf_range(-limit, limit)
		if env.get_biome_weights(x, z)[badlands] < cfg.min_badlands_weight:
			continue
		if not env.is_clear_for_decor(x, z, cfg.field_radius + cfg.clear_margin):
			continue
		if env.get_normal_y(x, z) < cfg.min_field_normal_y or not _far_from(env, x, z):
			continue
		fields.append(Vector3(x, env.get_height(x, z), z))
	for c: Vector3 in fields:
		var want := rng.randi_range(cfg.vents_per_field.x, cfg.vents_per_field.y)
		var placed := 0
		for attempt in cfg.vent_attempts * want:
			if placed >= want:
				break
			var a := rng.randf() * TAU
			var r := cfg.field_radius * sqrt(rng.randf()) if placed > 0 else 0.0
			var x := c.x + cos(a) * r
			var z := c.z + sin(a) * r
			if env.get_normal_y(x, z) < cfg.min_vent_normal_y:
				continue
			var ok := true
			for s: Vector3 in sites:
				if Vector2(s.x - x, s.z - z).length() < cfg.vent_spacing:
					ok = false
					break
			if ok:
				sites.append(Vector3(x, env.get_height(x, z), z))
				placed += 1


func _far_from(env: GameEnvironment, x: float, z: float) -> bool:
	for n: String in env.get_poi_names():
		var p := env.get_poi(n)
		if Vector2(p.x - x, p.z - z).length() < _cfg.poi_clearance:
			return false
	for f: Vector3 in fields:
		if Vector2(f.x - x, f.z - z).length() < _cfg.field_spacing:
			return false
	return true


## True when `pos` is within `radius` meters (horizontally) of any vent.
func is_near(pos: Vector3, radius: float) -> bool:
	for s: Vector3 in sites:
		if Vector2(s.x - pos.x, s.z - pos.z).length() <= radius:
			return true
	return false


# --- Visuals (clients) ------------------------------------------------------------------------------

func build_visuals(env: GameEnvironment, parent: Node3D) -> void:
	var root := Node3D.new()
	root.name = "VentFields"
	parent.add_child(root)
	var mouth_mat := StandardMaterial3D.new()
	mouth_mat.albedo_color = _cfg.mouth_color
	mouth_mat.roughness = 0.95
	var glow_mat := StandardMaterial3D.new()
	glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow_mat.albedo_color = _cfg.glow_color
	glow_mat.emission_enabled = true
	glow_mat.emission = _cfg.glow_color
	glow_mat.emission_energy_multiplier = _cfg.glow_energy
	var mouth := CylinderMesh.new()
	mouth.top_radius = _cfg.mouth_radius.x
	mouth.bottom_radius = _cfg.mouth_radius.y
	mouth.height = _cfg.mouth_height
	mouth.radial_segments = 10
	mouth.rings = 1
	mouth.material = mouth_mat
	var glow := CylinderMesh.new()
	glow.top_radius = _cfg.mouth_radius.x * 0.8
	glow.bottom_radius = _cfg.mouth_radius.x * 0.8
	glow.height = 0.02
	glow.radial_segments = 10
	glow.rings = 1
	glow.material = glow_mat
	var scorch_mat := StandardMaterial3D.new()
	scorch_mat.vertex_color_use_as_albedo = true
	scorch_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	scorch_mat.roughness = 1.0
	scorch_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	for fi in fields.size():
		var c := fields[fi]
		var ground := MeshInstance3D.new()
		ground.name = "Scorch_%d" % fi
		ground.mesh = _scorch_mesh(env, c)
		ground.material_override = scorch_mat
		ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(ground)
	for i in sites.size():
		var s := sites[i]
		var m := MeshInstance3D.new()
		m.name = "VentMouth_%d" % i
		m.mesh = mouth
		m.position = s + Vector3.UP * (_cfg.mouth_height * 0.5 - _cfg.scorch_lift)
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(m)
		var g := MeshInstance3D.new()
		g.name = "VentGlow_%d" % i
		g.mesh = glow
		g.position = s + Vector3.UP * (_cfg.mouth_height - _cfg.scorch_lift + 0.01)
		root.add_child(g)
		root.add_child(_steam(s + Vector3.UP * _cfg.mouth_height, "Steam_%d" % i))


## A terrain-hugging grid over the field, dark where the ground is scorched (alpha fades out).
func _scorch_mesh(env: GameEnvironment, c: Vector3) -> ArrayMesh:
	var half := _cfg.field_radius + _cfg.scorch_radius
	var n := int(ceil(half * 2.0 / _cfg.scorch_cell)) + 1
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var norms := PackedVector3Array()
	for j in n:
		for i in n:
			var x := c.x - half + i * _cfg.scorch_cell
			var z := c.z - half + j * _cfg.scorch_cell
			verts.append(Vector3(x, env.get_height(x, z) + _cfg.scorch_lift, z))
			norms.append(Vector3.UP)
			var a := (1.0 - smoothstep(0.0, half, Vector2(x - c.x, z - c.z).length())) * _cfg.field_scorch_alpha
			for s: Vector3 in sites:
				var d := Vector2(s.x - x, s.z - z).length()
				a = maxf(a, (1.0 - smoothstep(_cfg.scorch_radius * 0.3, _cfg.scorch_radius, d)) * _cfg.scorch_color.a)
			# Break the edge up a little so the scorch doesn't read as a perfect disc.
			a *= 0.75 + 0.25 * sin(x * 1.7 + z * 2.3)
			cols.append(Color(_cfg.scorch_color, a))
	var idx := PackedInt32Array()
	for j in n - 1:
		for i in n - 1:
			var k := j * n + i
			idx.append_array([k, k + 1, k + n, k + 1, k + n + 1, k + n])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Steam rising from a vent (cheap billboards; trimmed by the particle preset via PARTICLE_GROUP).
func _steam(pos: Vector3, node_name: String) -> GPUParticles3D:
	var col := _cfg.steam_color
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color(col, 0.0), col, Color(col, 0.0)])
	ramp.offsets = PackedFloat32Array([0.0, 0.2, 1.0])
	var ramp_tex := GradientTexture1D.new()
	ramp_tex.gradient = ramp
	var puff := Gradient.new()
	puff.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	var tex := GradientTexture2D.new()
	tex.gradient = puff
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 32
	tex.height = 32
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3.UP
	pm.spread = 10.0
	pm.initial_velocity_min = _cfg.steam_height / _cfg.steam_lifetime * 0.7
	pm.initial_velocity_max = _cfg.steam_height / _cfg.steam_lifetime * 1.2
	pm.gravity = Vector3(0.25, -0.1, 0.1)
	pm.scale_min = _cfg.steam_size.x
	pm.scale_max = _cfg.steam_size.y
	pm.color_ramp = ramp_tex
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = _cfg.mouth_radius.x
	var qm := StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.vertex_color_use_as_albedo = true
	qm.albedo_texture = tex
	var quad := QuadMesh.new()
	quad.material = qm
	var p := GPUParticles3D.new()
	p.name = node_name
	p.amount = _cfg.steam_amount
	p.lifetime = _cfg.steam_lifetime
	p.process_material = pm
	p.draw_pass_1 = quad
	p.position = pos
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-4, -1, -4), Vector3(8, _cfg.steam_height * 2.0, 8))
	p.add_to_group(GameEnvironment.PARTICLE_GROUP)
	return p
