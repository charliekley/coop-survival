class_name BiomeMap
extends RefCounted
## Which biome is where: a pure function of the world seed and the POIs, so the host (resource
## placement), every client (terrain colour, flora) and tests agree. Weights blend smoothly at borders.
##
## Each biome scores a low-frequency noise field plus a bonus near its home POI; the scores are sharpened
## and normalised into weights. The crash site is always meadow so the starting area never changes.
## Two views of the same map: `weights` (crisp, gameplay: get_biome, landforms, resources) and
## `blend_weights` (visuals: ground colour, flora mix, ambience) = the crisp weights blurred over
## `biome_blend_radius` on a coarse cached grid and sampled at a domain-warped position, so the dominant
## biome agrees while the ground blends over a wide, meandering band.

enum Biome { MEADOW, GROVE, BADLANDS, BARRENS }

## Stable ids (used by data: NodeSpawnRule.biome) and display names, indexed by Biome.
const IDS: Array[String] = ["meadow", "grove", "badlands", "barrens"]
const NAMES: Array[String] = ["Teal Meadows", "Glow Grove", "Rust Badlands", "Crystal Barrens"]
## Home POI of each biome ("" = none).
const HOME_POIS: Array[String] = ["crash_site", "grove", "ore_field", "cave"]
## Overrides every other score inside biome_core_radius of a home POI.
const CORE_BONUS: float = 4.0

var _cfg: EnvironmentConfig
var _noise: Array[FastNoiseLite] = []
var _homes: Array[Vector2] = []
var _warp_x: FastNoiseLite
var _warp_z: FastNoiseLite
## Blurred crisp weights on a grid of `biome_blend_cell` meters (4 floats per node), built in setup.
var _blend: PackedFloat32Array = PackedFloat32Array()
var _blend_n: int = 0
var _blend_half: float = 0.0


func setup(world_seed: int, pois: Dictionary, cfg: EnvironmentConfig) -> void:
	_cfg = cfg
	_noise.clear()
	_homes.clear()
	for i in IDS.size():
		var n := FastNoiseLite.new()
		n.seed = world_seed + 3 + i * 17
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = cfg.biome_frequency
		n.fractal_octaves = 2
		_noise.append(n)
		var home: Vector3 = pois.get(HOME_POIS[i], Vector3.ZERO)
		_homes.append(Vector2(home.x, home.z))
	_warp_x = _make_warp(world_seed + 101, cfg)
	_warp_z = _make_warp(world_seed + 157, cfg)
	_build_blend()


static func _make_warp(noise_seed: int, cfg: EnvironmentConfig) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = noise_seed
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = cfg.biome_blend_warp_frequency
	n.fractal_octaves = 3
	return n


## Blend weights (meadow, grove, badlands, barrens), summing to 1. Crisp borders (gameplay).
func weights(x: float, z: float) -> Vector4:
	return _normalised(_scores(x, z), _cfg.biome_sharpness)


## Soft visual weights: the crisp weights blurred (cached grid, bilinear) and sampled at a domain-warped
## position, so borders are wide and wander (ground colour, flora intermingling). Sum to 1.
func blend_weights(x: float, z: float) -> Vector4:
	if _blend_n < 2:
		return weights(x, z)
	var wx := x + _warp_x.get_noise_2d(x, z) * _cfg.biome_blend_warp
	var wz := z + _warp_z.get_noise_2d(x, z) * _cfg.biome_blend_warp
	var cell := _cfg.biome_blend_cell
	var fx := clampf((wx + _blend_half) / cell, 0.0, _blend_n - 1.001)
	var fz := clampf((wz + _blend_half) / cell, 0.0, _blend_n - 1.001)
	var i := int(fx)
	var j := int(fz)
	var a := _blend_at(i, j).lerp(_blend_at(i + 1, j), fx - i)
	var b := _blend_at(i, j + 1).lerp(_blend_at(i + 1, j + 1), fx - i)
	return a.lerp(b, fz - j)


func _blend_at(i: int, j: int) -> Vector4:
	var k := (j * _blend_n + i) * 4
	return Vector4(_blend[k], _blend[k + 1], _blend[k + 2], _blend[k + 3])


## Samples the crisp weights on a coarse grid (a margin wider than the world, for the warp) and blurs
## them with a separable gaussian of sigma `biome_blend_radius` / 2.
func _build_blend() -> void:
	var cell := _cfg.biome_blend_cell
	_blend_half = _cfg.world_size * 0.5 + _cfg.biome_blend_warp + cell
	_blend_n = int(ceil(_blend_half * 2.0 / cell)) + 1
	var n := _blend_n
	var src := PackedFloat32Array()
	src.resize(n * n * 4)
	for j in n:
		for i in n:
			var w := weights(-_blend_half + i * cell, -_blend_half + j * cell)
			var k := (j * n + i) * 4
			src[k] = w.x
			src[k + 1] = w.y
			src[k + 2] = w.z
			src[k + 3] = w.w
	var sigma := maxf(_cfg.biome_blend_radius * 0.5 / cell, 0.01)
	var r := int(ceil(sigma * 2.0))
	var kernel := PackedFloat32Array()
	var ksum := 0.0
	for t in range(-r, r + 1):
		var v := exp(-0.5 * t * t / (sigma * sigma))
		kernel.append(v)
		ksum += v
	for t in kernel.size():
		kernel[t] /= ksum
	var tmp := _blur_pass(src, n, kernel, r, true)
	_blend = _blur_pass(tmp, n, kernel, r, false)


static func _blur_pass(src: PackedFloat32Array, n: int, kernel: PackedFloat32Array, r: int, along_x: bool) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(src.size())
	for j in n:
		for i in n:
			var acc := Vector4.ZERO
			for t in range(-r, r + 1):
				var si := clampi(i + t, 0, n - 1) if along_x else i
				var sj := j if along_x else clampi(j + t, 0, n - 1)
				var k := (sj * n + si) * 4
				acc += Vector4(src[k], src[k + 1], src[k + 2], src[k + 3]) * kernel[t + r]
			var o := (j * n + i) * 4
			out[o] = acc.x
			out[o + 1] = acc.y
			out[o + 2] = acc.z
			out[o + 3] = acc.w
	return out


static func _normalised(scores: PackedFloat32Array, sharpness: float) -> Vector4:
	var w := Vector4.ZERO
	var total := 0.0
	for i in 4:
		w[i] = pow(maxf(scores[i], 0.0), sharpness)
		total += w[i]
	if total <= 0.0:
		return Vector4(1, 0, 0, 0)
	return w / total


## Raw (unsharpened) score of each biome at x/z.
func _scores(x: float, z: float) -> PackedFloat32Array:
	var scores := PackedFloat32Array()
	scores.resize(IDS.size())
	var noise := PackedFloat32Array()
	noise.resize(IDS.size())
	var dist := PackedFloat32Array()
	dist.resize(IDS.size())
	for i in IDS.size():
		noise[i] = _noise[i].get_noise_2d(x, z)
		# Noise-warped distance so the borders around home regions wander instead of running straight.
		dist[i] = Vector2(x, z).distance_to(_homes[i]) + noise[i] * _cfg.biome_border_warp
	for i in IDS.size():
		var s := 0.5 + 0.5 * noise[i]
		var d := dist[i]
		s += _cfg.biome_home_bonus * (1.0 - smoothstep(_cfg.biome_home_radius * 0.5, _cfg.biome_home_radius, d))
		# The home POI itself always belongs to its biome. Where two cores overlap (the ore field can lie
		# under 100 m from the crash site) the nearer home owns the core, else the meadow core swallowed
		# half the badlands around the ore field.
		var nearest_other := INF
		for j in IDS.size():
			if j != i:
				nearest_other = minf(nearest_other, dist[j])
		var owns := smoothstep(-_cfg.biome_core_margin, _cfg.biome_core_margin, nearest_other - d)
		s += CORE_BONUS * owns * (1.0 - smoothstep(_cfg.biome_core_radius, _cfg.biome_core_radius * 1.8, d))
		if i == Biome.MEADOW:
			s += _cfg.biome_meadow_bias
		scores[i] = s
	return scores


## The dominant biome at x/z (Biome value).
func biome_at(x: float, z: float) -> int:
	var w := weights(x, z)
	var best := 0
	for i in range(1, 4):
		if w[i] > w[best]:
			best = i
	return best


func id_at(x: float, z: float) -> String:
	return IDS[biome_at(x, z)]


static func display_name(biome: int) -> String:
	return NAMES[clampi(biome, 0, NAMES.size() - 1)]
