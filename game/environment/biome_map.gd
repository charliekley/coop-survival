class_name BiomeMap
extends RefCounted
## Which biome is where: a pure function of the world seed and the POIs, so the host (resource
## placement), every client (terrain colour, flora) and tests agree. Weights blend smoothly at borders.
##
## Each biome scores a low-frequency noise field plus a bonus near its home POI; the scores are sharpened
## and normalised into weights. The crash site is always meadow so the starting area never changes.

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


## Blend weights (meadow, grove, badlands, barrens), summing to 1.
func weights(x: float, z: float) -> Vector4:
	var scores := PackedFloat32Array()
	scores.resize(IDS.size())
	var total := 0.0
	for i in IDS.size():
		var n := _noise[i].get_noise_2d(x, z)
		var s := 0.5 + 0.5 * n
		# Noise-warped distance so the borders around home regions wander instead of running straight.
		var d := Vector2(x, z).distance_to(_homes[i]) + n * _cfg.biome_border_warp
		s += _cfg.biome_home_bonus * (1.0 - smoothstep(_cfg.biome_home_radius * 0.5, _cfg.biome_home_radius, d))
		# The home POI itself always belongs to its biome.
		s += CORE_BONUS * (1.0 - smoothstep(_cfg.biome_core_radius, _cfg.biome_core_radius * 1.8, d))
		if i == Biome.MEADOW:
			s += _cfg.biome_meadow_bias
		var w := pow(maxf(s, 0.0), _cfg.biome_sharpness)
		scores[i] = w
		total += w
	if total <= 0.0:
		return Vector4(1, 0, 0, 0)
	return Vector4(scores[0], scores[1], scores[2], scores[3]) / total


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
