class_name VentFields
extends RefCounted
## Thermal vent fields in the badlands: deterministic from the seed (own RNG, so nothing else moves),
## kept clear of POIs, landmarks and routes. `place` is pure data (host and headless runs agree);
## `build_visuals` adds vent mouths with a molten glow and steam plumes on clients;
## `build_scorch_image` the charred ground the terrain shader draws.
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


## Charred ground as an R8 image over the whole world, `scorch_cell` m per texel (0 = clean, 1 = black):
## a faint tint over each field, dark round every vent, edges broken up. The terrain shader samples it
## (EnvMaterials.set_scorch_map), so the scorch lies in the ground itself: lit, shadowed, no z-fighting.
func build_scorch_image(env: GameEnvironment) -> Image:
	var cell := maxf(_cfg.scorch_cell, 0.1)
	var n := int(ceil(env.get_world_size() / cell))
	var corner := scorch_corner(env)
	var img := Image.create(n, n, false, Image.FORMAT_L8)
	var half := _cfg.field_radius + _cfg.scorch_radius
	for c: Vector3 in fields:
		var i0 := clampi(int(floor((c.x - half - corner.x) / cell)), 0, n - 1)
		var i1 := clampi(int(ceil((c.x + half - corner.x) / cell)), 0, n - 1)
		var j0 := clampi(int(floor((c.z - half - corner.y) / cell)), 0, n - 1)
		var j1 := clampi(int(ceil((c.z + half - corner.y) / cell)), 0, n - 1)
		for j in range(j0, j1 + 1):
			for i in range(i0, i1 + 1):
				var x := corner.x + (i + 0.5) * cell
				var z := corner.y + (j + 0.5) * cell
				# Ragged edges: distances are stretched a little by a ripple so nothing reads as a perfect disc,
				# while the ground right at a vent stays fully charred.
				var ripple := 1.0 + _cfg.scorch_edge_ripple * sin(x * 1.7 + z * 2.3)
				var a := (1.0 - smoothstep(0.0, half, Vector2(x - c.x, z - c.z).length() * ripple)) * _cfg.field_scorch_alpha
				for s: Vector3 in sites:
					var d := Vector2(s.x - x, s.z - z).length() * ripple
					a = maxf(a, (1.0 - smoothstep(_cfg.scorch_radius * 0.3, _cfg.scorch_radius, d)) * _cfg.scorch_color.a)
				a = maxf(a, img.get_pixel(i, j).r)
				img.set_pixel(i, j, Color(a, a, a))
	return img


func build_scorch_texture(env: GameEnvironment) -> ImageTexture:
	return ImageTexture.create_from_image(build_scorch_image(env))


## World x/z of the scorch image's first texel corner.
func scorch_corner(env: GameEnvironment) -> Vector2:
	var h := env.get_world_size() * 0.5
	return Vector2(-h, -h)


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
	pm.gravity = Vector3(0.53, -0.1, 0.17)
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
	p.preprocess = minf(1.6,p.lifetime)
	p.process_material = pm
	p.draw_pass_1 = quad
	p.position = pos
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-4, -1, -4), Vector3(8, _cfg.steam_height * 2.0, 8))
	p.add_to_group(GameEnvironment.PARTICLE_GROUP)
	return p
