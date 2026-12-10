class_name NodePlacer
extends RefCounted
## Pure, deterministic resource node placement: same seed + same POIs + same height function =>
## identical list (so ids 1..N stay valid in saves). No nodes, no networking.

## Returns Array of {"def": String, "pos": Vector3, "yaw": float, "scale": float}; the index + 1 is the node id.
## `pois`: {name: Vector3}; `height_fn(x, z) -> float`; `biome_fn(x, z) -> String` (biome id) is needed
## for rules with a `biome`; without it those rules place nothing.
static func generate(world_seed: int, pois: Dictionary, world_size: float, height_fn: Callable, cfg: GatherConfig,
		biome_fn: Callable = Callable()) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([world_seed, cfg.seed_salt])
	var half := world_size * 0.5 - cfg.world_margin
	var pod: Vector3 = pois.get("pod", Vector3.ZERO)
	var grid: Dictionary = {}
	var out: Array[Dictionary] = []
	for rule: NodeSpawnRule in cfg.rules:
		var center: Vector3 = pois.get(rule.poi, Vector3.ZERO)
		if not rule.biome.is_empty() and not biome_fn.is_valid():
			continue
		var attempts := cfg.placement_attempts * (cfg.biome_attempts_mult if not rule.biome.is_empty() else 1)
		for i in rule.count:
			for attempt in attempts:
				var x: float
				var z: float
				if rule.poi.is_empty():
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
