class_name GrassMask
extends RefCounted
## Where ground cover grows: a world-aligned grid (GrassConfig.mask_cell) of density 0..1 plus the biome
## weights, baked once from the terrain height grid, biomes, footpaths, rock formations, POI exclusions,
## the crash site and flora bases, then refreshed where the ground wears (GameEnvironment.get_wear) or a
## foundation is built. Pure data: built and tested headless; GrassField uploads it as a texture.
## Texel (i, j) sits at world (-half + i * cell, -half + j * cell); R = density, G/B/A = grove/badlands/
## barrens weights (the meadow is the remainder), like the terrain's vertex colours.

## Optional GameEnvironment method `get_wear(x, z) -> float` (0 = untouched .. 1 = bare trail).
const WEAR_METHOD: StringName = &"get_wear"
## The bake takes seconds on a laptop, so it moves the loading bar through this span every few rows.
const LOADING_SPAN := Vector2(0.79, 0.86)
const LOADING_ROWS := 12

var cell: float = 2.0
var size: int = 0
var half: float = 0.0
## Density before wear (row-major, z rows).
var base_density: PackedFloat32Array = PackedFloat32Array()
## Density after wear and foundations (what is drawn).
var density: PackedFloat32Array = PackedFloat32Array()
## 4 floats per texel: biome weights (meadow, grove, badlands, barrens).
var biomes: PackedFloat32Array = PackedFloat32Array()
## Foundations / keep-outs added at runtime: (x, z, radius).
var keepouts: Array[Vector3] = []

var _cfg: GrassConfig
var _env: GameEnvironment
var _heights: PackedFloat32Array
var _grid_n: int = 0
var _grid_cell: float = 2.0
var _patch: FastNoiseLite
var _crash: Vector2 = Vector2.ZERO
var _pod: Vector2 = Vector2.ZERO
## Decor exclusions (x, z, radius) other than the crash site.
var _exclusions: Array[Vector3] = []
## Per texel: the lowest surface normal Y around it (see build).
var _flat: PackedFloat32Array = PackedFloat32Array()
## Per texel 0..1: may grass grow here at all (see _allowed).
var _allow: PackedFloat32Array = PackedFloat32Array()
## Rock zones (x, z, radius) bucketed by Vector2i cell of _rock_bucket() metres.
var _rocks: Dictionary = {}


## Bakes the mask. `heights` is TerrainBuilder.heights (grid of env.config.cell_size); `tufts` are
## (x, z, scale) of flora bases that get a little grass around them.
func build(env: GameEnvironment, heights: PackedFloat32Array, cfg: GrassConfig, tufts: PackedVector3Array = PackedVector3Array()) -> void:
	_cfg = cfg
	_env = env
	_heights = heights
	_grid_cell = env.config.cell_size
	_grid_n = TerrainBuilder.grid_size(env.config)
	cell = cfg.mask_cell
	half = env.config.world_size * 0.5
	size = int(env.config.world_size / cell) + 1
	_patch = FastNoiseLite.new()
	_patch.seed = env.world_seed + 41
	_patch.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_patch.frequency = cfg.patch_frequency
	_patch.fractal_octaves = 3
	base_density.resize(size * size)
	_allow.resize(size * size)
	density.resize(size * size)
	biomes.resize(size * size * 4)
	_zones_by_cell(env.get_rock_zones())
	var crash := env.get_poi("crash_site")
	var pod := env.get_poi("pod")
	_crash = Vector2(crash.x, crash.z)
	_pod = Vector2(pod.x, pod.z)
	_exclusions.clear()
	for ex: Vector3 in env.get_decor_exclusions():
		# The crash site has its own soft bare patch (crash_bare).
		if not Vector2(ex.x, ex.y).is_equal_approx(_crash):
			_exclusions.append(ex)
	# No blades through the walls and deck of the crash wreck's rooms.
	_exclusions.append(WreckInterior.node_keepout(env))
	# Steepest ground around each texel (itself and its 8 neighbours): grass fades in the shader between
	# texels, so a texel next to a cliff must already be bare.
	var ny := PackedFloat32Array()
	ny.resize(size * size)
	# Default grids coincide. Avoid four bilinear interpolations per texel on this path.
	var aligned := size == _grid_n and cell == _grid_cell
	for j in size:
		for i in size:
			var k := j * size + i
			if aligned and i > 0 and i < size - 2 and j > 0 and j < size - 2:
				ny[k] = Vector3(heights[k - 1] - heights[k + 1], 2.0 * cell,
						heights[k - size] - heights[k + size]).normalized().y
			else:
				ny[k] = _grid_normal_y(-half + i * cell, -half + j * cell)
	_flat.resize(size * size)
	for j in size:
		if j % LOADING_ROWS == 0:
			env.report_loading(lerpf(LOADING_SPAN.x, LOADING_SPAN.y, 0.3 * j / size))
		for i in size:
			var lo := 1.0
			for dj in range(maxi(j - 1, 0), mini(j + 2, size)):
				for di in range(maxi(i - 1, 0), mini(i + 2, size)):
					lo = minf(lo, ny[dj * size + di])
			_flat[j * size + i] = lo
	for j in size:
		if j % LOADING_ROWS == 0:
			env.report_loading(lerpf(LOADING_SPAN.x, LOADING_SPAN.y, 0.3 + 0.7 * j / size))
		for i in size:
			var x := -half + i * cell
			var z := -half + j * cell
			var w := env.get_biome_weights(x, z)
			var k := j * size + i
			biomes[k * 4] = w.x
			biomes[k * 4 + 1] = w.y
			biomes[k * 4 + 2] = w.z
			biomes[k * 4 + 3] = w.w
			_allow[k] = _allowed(x, z)
			base_density[k] = _density(x, z, w, _allow[k])
	_add_tufts(tufts)
	refresh_all()


## Density 0..1 at world x/z (nearest texel).
func density_at(x: float, z: float) -> float:
	var k := _index(x, z)
	return density[k] if k >= 0 else 0.0


func biome_weights_at(x: float, z: float) -> Vector4:
	var k := _index(x, z)
	if k < 0:
		return Vector4(1, 0, 0, 0)
	return Vector4(biomes[k * 4], biomes[k * 4 + 1], biomes[k * 4 + 2], biomes[k * 4 + 3])


## Re-applies wear and keep-outs to every texel.
func refresh_all() -> void:
	refresh_rect(Rect2(-half, -half, half * 2.0, half * 2.0))


## Re-applies wear and keep-outs inside `rect` (world x/z). Returns true when any texel changed.
func refresh_rect(rect: Rect2) -> bool:
	var i0 := clampi(int(floor((rect.position.x + half) / cell)), 0, size - 1)
	var j0 := clampi(int(floor((rect.position.y + half) / cell)), 0, size - 1)
	var i1 := clampi(int(ceil((rect.end.x + half) / cell)), 0, size - 1)
	var j1 := clampi(int(ceil((rect.end.y + half) / cell)), 0, size - 1)
	var wear := _env != null and _env.has_method(WEAR_METHOD)
	var changed := false
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var k := j * size + i
			var x := -half + i * cell
			var z := -half + j * cell
			var d := base_density[k]
			if d > 0.0 and wear:
				d *= 1.0 - clampf(float(_env.call(WEAR_METHOD, x, z)), 0.0, 1.0) * _cfg.path_clear
			if d > 0.0:
				d *= _keepout_factor(x, z)
			if absf(d - density[k]) > 0.001:
				density[k] = d
				changed = true
	return changed


## A bare circle (building foundation, ...). Returns the rect that needs re-uploading.
func add_keepout(x: float, z: float, radius: float) -> Rect2:
	keepouts.append(Vector3(x, z, radius))
	var r := radius + cell
	var rect := Rect2(x - r, z - r, r * 2.0, r * 2.0)
	refresh_rect(rect)
	return rect


func remove_keepout(x: float, z: float) -> Rect2:
	for i in keepouts.size():
		var k := keepouts[i]
		if is_equal_approx(k.x, x) and is_equal_approx(k.y, z):
			keepouts.remove_at(i)
			var r := k.z + cell
			var rect := Rect2(x - r, z - r, r * 2.0, r * 2.0)
			refresh_rect(rect)
			return rect
	return Rect2()


## RGBA8 image of the mask (R density, G/B/A grove/badlands/barrens).
func to_image() -> Image:
	var bytes := PackedByteArray()
	bytes.resize(size * size * 4)
	for k in size * size:
		bytes[k * 4] = int(clampf(density[k], 0.0, 1.0) * 255.0 + 0.5)
		bytes[k * 4 + 1] = int(biomes[k * 4 + 1] * 255.0 + 0.5)
		bytes[k * 4 + 2] = int(biomes[k * 4 + 2] * 255.0 + 0.5)
		bytes[k * 4 + 3] = int(biomes[k * 4 + 3] * 255.0 + 0.5)
	return Image.create_from_data(size, size, false, Image.FORMAT_RGBA8, bytes)


## Writes the density of `rect` into `img` (made by to_image).
func write_rect(img: Image, rect: Rect2) -> void:
	var i0 := clampi(int(floor((rect.position.x + half) / cell)), 0, size - 1)
	var j0 := clampi(int(floor((rect.position.y + half) / cell)), 0, size - 1)
	var i1 := clampi(int(ceil((rect.end.x + half) / cell)), 0, size - 1)
	var j1 := clampi(int(ceil((rect.end.y + half) / cell)), 0, size - 1)
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var k := j * size + i
			var c := img.get_pixel(i, j)
			c.r = clampf(density[k], 0.0, 1.0)
			img.set_pixel(i, j, c)


## Terrain height grid as a 32-bit float image (one texel per grid vertex; the shader rebuilds the
## terrain's exact triangles from it).
static func height_image(heights: PackedFloat32Array, n: int) -> Image:
	return Image.create_from_data(n, n, false, Image.FORMAT_RF, heights.to_byte_array())


func _index(x: float, z: float) -> int:
	var i := int(roundf((x + half) / cell))
	var j := int(roundf((z + half) / cell))
	if i < 0 or j < 0 or i >= size or j >= size:
		return -1
	return j * size + i


func _density(x: float, z: float, w: Vector4, allowed: float) -> float:
	var d := _cfg.biome_density.dot(w) * allowed
	if d <= 0.0:
		return 0.0
	var p := smoothstep(_cfg.patch_band.x, _cfg.patch_band.y, 0.5 + 0.5 * _patch.get_noise_2d(x, z))
	return d * lerpf(1.0, p, _cfg.patchiness)


## 0..1: may grass grow here at all (slope, footpaths, crash site, pod, POI exclusions, rock formations).
func _allowed(x: float, z: float) -> float:
	var k := _index(x, z)
	var d := smoothstep(_cfg.slope_cut.x, _cfg.slope_cut.y, _flat[k] if k >= 0 else 0.0)
	if d <= 0.0:
		return 0.0
	d *= 1.0 - _env.get_path_mask(x, z) * _cfg.path_clear
	d *= smoothstep(_cfg.crash_bare.x, _cfg.crash_bare.y, Vector2(x, z).distance_to(_crash))
	if d <= 0.0 or Vector2(x, z).distance_to(_pod) < _cfg.pod_bare_radius:
		return 0.0
	for ex: Vector3 in _exclusions:
		if Vector2(x - ex.x, z - ex.y).length() < ex.z + _cfg.exclusion_margin:
			return 0.0
	var bucket := _rock_bucket()
	var key := Vector2i(floori(x / bucket), floori(z / bucket))
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var neighbour := key + Vector2i(dx, dz)
			if not _rocks.has(neighbour):
				continue
			for r: Vector3 in _rocks[neighbour]:
				var dd := Vector2(x - r.x, z - r.y).length() - r.z - _cfg.rock_margin
				if dd < 0.0:
					return 0.0
				d *= smoothstep(0.0, cell, dd)
	return d


func _keepout_factor(x: float, z: float) -> float:
	var f := 1.0
	for k: Vector3 in keepouts:
		var dd := Vector2(x - k.x, z - k.y).length() - k.z
		if dd < 0.0:
			return 0.0
		f *= smoothstep(0.0, cell, dd)
	return f


func _add_tufts(tufts: PackedVector3Array) -> void:
	if _cfg.flora_tuft_boost <= 0.0:
		return
	for t: Vector3 in tufts:
		var r := _cfg.flora_tuft_radius * maxf(t.z, 1.0)
		var reach := int(ceil(r / cell))
		var ci := int(roundf((t.x + half) / cell))
		var cj := int(roundf((t.y + half) / cell))
		for j in range(cj - reach, cj + reach + 1):
			for i in range(ci - reach, ci + reach + 1):
				if i < 0 or j < 0 or i >= size or j >= size:
					continue
				var k := j * size + i
				var x := -half + i * cell
				var z := -half + j * cell
				var boost := _cfg.flora_tuft_boost * (1.0 - smoothstep(r * 0.4, r, Vector2(x - t.x, z - t.y).length()))
				base_density[k] = maxf(base_density[k], boost * _allow[k])


func _zones_by_cell(zones: Array[Vector3]) -> void:
	_rocks.clear()
	var bucket := _rock_bucket()
	for z: Vector3 in zones:
		var key := Vector2i(floori(z.x / bucket), floori(z.y / bucket))
		if not _rocks.has(key):
			_rocks[key] = []
		(_rocks[key] as Array).append(z)


## Bucket size (m) of the rock-zone lookup: big enough that a zone only reaches its neighbours.
func _rock_bucket() -> float:
	return maxf(_env.config.rock_cell_size, cell * 4.0)


## Surface normal Y from the terrain height grid (bilinear heights, central differences of one cell).
func _grid_normal_y(x: float, z: float) -> float:
	var e := _grid_cell
	var dx := _grid_height(x - e, z) - _grid_height(x + e, z)
	var dz := _grid_height(x, z - e) - _grid_height(x, z + e)
	return Vector3(dx, 2.0 * e, dz).normalized().y


func _grid_height(x: float, z: float) -> float:
	var fx := clampf((x + half) / _grid_cell, 0.0, _grid_n - 1.001)
	var fz := clampf((z + half) / _grid_cell, 0.0, _grid_n - 1.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var n := _grid_n
	var a := lerpf(_heights[j * n + i], _heights[j * n + i + 1], tx)
	var b := lerpf(_heights[(j + 1) * n + i], _heights[(j + 1) * n + i + 1], tx)
	return lerpf(a, b, tz)
