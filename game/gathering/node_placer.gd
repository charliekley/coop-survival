class_name NodePlacer
extends RefCounted
## Pure, deterministic resource node placement: same seed + same POIs + same height function =>
## identical list (so ids 1..N stay valid in saves). No nodes, no networking.

## Returns Array of {"def": String, "pos": Vector3, "yaw": float, "scale": float}; the index + 1 is the node id.
## `pois`: {name: Vector3}; `height_fn(x, z) -> float`; `biome_fn(x, z) -> String` (biome id) is needed
## for rules with a `biome`; without it those rules place nothing.
## `site_groups`: {group: Array[Vector3]} for rules with a `site_group` (vent fields, landmarks).
## Rules from index cfg.shared_rng_rules on draw from their own RNG (seeded by their index), so adding a
## rule never moves the nodes of another and old worlds keep theirs.
static func generate(world_seed: int, pois: Dictionary, world_size: float, height_fn: Callable, cfg: GatherConfig,
		biome_fn: Callable = Callable(), site_groups: Dictionary = {}) -> Array[Dictionary]:
	var shared := RandomNumberGenerator.new()
	shared.seed = hash([world_seed, cfg.seed_salt])
	var half := world_size * 0.5 - cfg.world_margin
	var pod: Vector3 = pois.get("pod", Vector3.ZERO)
	var grid: Dictionary = {}
	var out: Array[Dictionary] = []
	for rule_index in cfg.rules.size():
		var rule: NodeSpawnRule = cfg.rules[rule_index]
		var rng := shared
		if rule_index >= cfg.shared_rng_rules:
			rng = RandomNumberGenerator.new()
			rng.seed = hash([world_seed, cfg.seed_salt, rule_index])
		var center: Vector3 = pois.get(rule.poi, Vector3.ZERO)
		var weighted := not rule.biome_weights.is_empty()
		if (not rule.biome.is_empty() or weighted) and not biome_fn.is_valid():
			continue
		if not rule.poi.is_empty() and rule_index >= cfg.shared_rng_rules and not pois.has(rule.poi):
			continue
		var sites: Array = site_groups.get(rule.site_group, []) if not rule.site_group.is_empty() else []
		if not rule.site_group.is_empty() and sites.is_empty():
			continue
		var limited := not rule.biome.is_empty() or weighted or rule.max_normal_y < 1.0
		var attempts := cfg.placement_attempts * (cfg.biome_attempts_mult if limited else 1)
		for i in rule.count:
			if rule.chance < 1.0 and rng.randf() >= rule.chance:
				continue
			for attempt in attempts:
				var x: float
				var z: float
				if not sites.is_empty():
					var site: Vector3 = sites[rng.randi() % sites.size()]
					var sa := rng.randf() * TAU
					var sr := rng.randf_range(rule.radius_min, rule.radius_max)
					x = site.x + cos(sa) * sr
					z = site.z + sin(sa) * sr
				elif rule.poi.is_empty():
					x = rng.randf_range(-half, half)
					z = rng.randf_range(-half, half)
				else:
					var ang := rng.randf() * TAU
					var r := rng.randf_range(rule.radius_min, rule.radius_max)
					x = center.x + cos(ang) * r
					z = center.z + sin(ang) * r
				if absf(x) > half or absf(z) > half:
					continue
				if Vector2(x - pod.x, z - pod.z).length() < cfg.pod_exclusion_radius:
					continue
				if _too_close(grid, x, z, cfg.min_node_spacing):
					continue
				if not rule.biome.is_empty() and str(biome_fn.call(x, z)) != rule.biome:
					continue
				if weighted and rng.randf() >= float(rule.biome_weights.get(str(biome_fn.call(x, z)), 0.0)):
					continue
				if rule.max_normal_y < 1.0 and normal_y(height_fn, x, z, cfg.slope_probe) > rule.max_normal_y:
					continue
				var key := _cell(x, z, cfg.min_node_spacing)
				var cell_list: Array = grid.get(key, [])
				cell_list.append(Vector2(x, z))
				grid[key] = cell_list
				out.append({
					"def": rule.node_id,
					"pos": Vector3(x, height_fn.call(x, z), z),
					"yaw": rng.randf() * TAU,
					"scale": rng.randf_range(0.85, 1.25),
				})
				break
	return out


## Moves placements that fall inside a keep-out zone (x, z, radius) to the zone's edge, straight away
## from its centre, and re-samples their height. Ids (list order) never change, so saves stay valid;
## used for landmarks added after a world was created.
static func push_out_of(placements: Array[Dictionary], zones: Array[Vector3], height_fn: Callable) -> void:
	for p: Dictionary in placements:
		var pos: Vector3 = p["pos"]
		for z: Vector3 in zones:
			var d := Vector2(pos.x - z.x, pos.z - z.y)
			if d.length() >= z.z:
				continue
			# A node dead on the centre goes along +X (any fixed direction keeps it deterministic).
			var dir := d.normalized() if d.length() > 0.001 else Vector2.RIGHT
			var out := Vector2(z.x, z.y) + dir * z.z
			pos = Vector3(out.x, height_fn.call(out.x, out.y), out.y)
		p["pos"] = pos


## Terrain normal Y at x/z from central differences of `height_fn` over `probe` meters.
static func normal_y(height_fn: Callable, x: float, z: float, probe: float) -> float:
	var gx := (float(height_fn.call(x + probe, z)) - float(height_fn.call(x - probe, z))) / (2.0 * probe)
	var gz := (float(height_fn.call(x, z + probe)) - float(height_fn.call(x, z - probe))) / (2.0 * probe)
	return 1.0 / sqrt(1.0 + gx * gx + gz * gz)


static func _cell(x: float, z: float, size: float) -> Vector2i:
	return Vector2i(floori(x / size), floori(z / size))


static func _too_close(grid: Dictionary, x: float, z: float, spacing: float) -> bool:
	var c := _cell(x, z, spacing)
	var p := Vector2(x, z)
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			for q: Vector2 in grid.get(Vector2i(c.x + dx, c.y + dz), []):
				if q.distance_to(p) < spacing:
					return true
	return false
