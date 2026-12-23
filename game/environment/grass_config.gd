class_name GrassConfig
extends Resource
## Ground cover (GrassField): thin GPU-instanced blades around the camera. Data: `grass_config.tres`.
## Per-biome values are Vector4 / arrays in BiomeMap order (meadow, grove, badlands, barrens).
## How much is drawn (density, radius, shadows) comes from the graphics preset (GraphicsPresetData.grass_*).

@export_group("Layout")
## Side of one chunk (m). Each chunk is one MultiMeshInstance3D (one draw call), frustum-culled whole.
@export var chunk_size: float = 12.0
## Clump spacing (m) of the dense chunks at preset grass_density 1.0 (lower density = wider spacing).
@export var near_spacing: float = 0.42
## Chunks farther than this fraction of the grass radius use the sparse lattice (spacing x sparse_factor).
@export_range(0.1, 1.0, 0.05) var near_fraction: float = 0.4
@export var sparse_factor: int = 2
## Blades per clump (each blade: `blade_segments` quads tapering to a point).
@export_range(1, 12) var blades_per_clump: int = 9
@export_range(1, 5) var blade_segments: int = 3
## Distant clumps keep their roots and tips but need fewer bends.
@export_range(1, 5) var distant_segments: int = 2
## Radius of one clump (m): blade roots spread around its centre.
@export var clump_spread: float = 0.2
## Grass sinks this far (m) below the ground at the root (hides the seam on uneven ground).
@export var root_sink: float = 0.03
## Over the last fraction of the radius blades shrink to nothing (no hard edge) ...
@export_range(0.05, 0.9, 0.05) var fade_fraction: float = 0.35
## ... and get this much wider at the far edge (thin blades alias into sparkles far away).
@export var far_widen: float = 1.6

@export_group("Density")
## Density per biome before patch noise (0..1).
@export var biome_density: Vector4 = Vector4(1.0, 0.85, 0.45, 0.05)
## Patchiness: world-space noise frequency (cycles per m), and the noise band mapped to 0..1 density.
@export var patch_frequency: float = 0.018
@export var patch_band: Vector2 = Vector2(0.2, 0.55)
## How much the patch noise thins the biome density (0 = uniform, 1 = full patches).
@export_range(0.0, 1.0, 0.05) var patchiness: float = 0.55
## Mask density x this = share of clumps drawn (above 1: lush patches fill in completely).
@export var density_gain: float = 1.35
## Slope cut-off: surface normal Y below `slope_cut.x` has no grass, full grass above `slope_cut.y`.
@export var slope_cut: Vector2 = Vector2(0.8, 0.9)
## Grass thins out on footpaths (EnvironmentConfig path mask) and worn ground (GameEnvironment.get_wear).
@export_range(0.0, 1.0, 0.05) var path_clear: float = 0.9
## Keep-outs (m): around rock formations (added to their radius) and decor exclusions (POIs).
@export var rock_margin: float = 0.6
@export var exclusion_margin: float = -2.0
## The crash site: bare (burnt) inside crash_bare.x, full grass from crash_bare.y (m from crash_site).
@export var crash_bare: Vector2 = Vector2(14.0, 30.0)
## Bare circle around the escape pod (m) and around each building foundation (m, past its half size).
@export var pod_bare_radius: float = 4.5
@export var foundation_margin: float = 0.6
## Extra grass tufts at the bases of flora: density added within this radius (m) of each plant.
@export var flora_tuft_radius: float = 1.6
@export_range(0.0, 1.0, 0.05) var flora_tuft_boost: float = 0.55
## Mask texels (m) of the density / biome texture; the height texture uses the terrain cell size.
@export var mask_cell: float = 2.0
## Seconds between refreshes of worn ground (get_wear) around the camera, and that window's size (m).
@export var wear_refresh_s: float = 2.0
@export var wear_window: float = 48.0

@export_group("Blades")
## Blade height (m) range per biome: x = min, y = max (Vector4 per biome).
@export var height_min: Vector4 = Vector4(0.28, 0.3, 0.16, 0.18)
@export var height_max: Vector4 = Vector4(0.62, 0.55, 0.4, 0.42)
## Blade width at the root (m) per biome.
@export var width: Vector4 = Vector4(0.045, 0.055, 0.035, 0.012)
## How far blades lean out of the clump (fraction of height) per biome.
@export var lean: Vector4 = Vector4(0.35, 0.55, 0.5, 0.25)
## Frill: sideways ripple along the blade (m) per biome (the grove's frilly fronds).
@export var frill: Vector4 = Vector4(0.0, 0.035, 0.0, 0.0)
## Tip colour per biome (sRGB): blades start at the ground colour and lighten toward this.
@export var tip_colors: PackedColorArray = PackedColorArray([
	Color(0.14, 0.56, 0.52), Color(0.68, 0.42, 0.92), Color(0.82, 0.5, 0.26), Color(0.8, 0.82, 0.9)])
## Ground colour multiplier at the root (fake ambient occlusion) and how far up (0..1) it fades.
@export_range(0.0, 1.0, 0.05) var root_darken: float = 0.45
@export_range(0.05, 1.0, 0.05) var root_fade: float = 0.45
## Share of the tip colour at the very tip (rest = ground colour).
@export_range(0.0, 1.0, 0.05) var tip_mix: float = 0.42
## Night glow of the blade tips per biome (lit from inside, faint; times the night glow).
@export var tip_glow: Vector4 = Vector4(0.12, 0.35, 0.0, 0.15)

@export_group("Wind")
## Shared with the flora shader (EnvMaterials.setup_wind): direction (x, z), strength (1 = a normal
## breeze: flora sway by FloraSpec.sway), gusts on top.
@export var wind_direction: Vector2 = Vector2(0.8, 0.6)
@export var wind_strength: float = 1.0
@export var wind_gust_strength: float = 0.8
## Gust field: world-space noise frequency (per m) and how fast it travels downwind (m/s).
@export var wind_gust_frequency: float = 0.025
@export var wind_gust_speed: float = 6.0
## Wind strength multiplier at full dust storm.
@export var storm_wind: float = 3.0
## Grass tip offset in a normal breeze (m per m of blade height).
@export var blade_wind: float = 0.35
## Blades bend away from the camera (the player's feet) within this radius (m), this far (m at the tip).
@export var push_radius: float = 0.75
@export var push_strength: float = 0.2
## Blades within `near_widen_radius` (m) of the camera are up to `near_widen` x wider, so the grass right
## at the player's feet reads as a lush carpet rather than a few thin strands (no extra blades).
@export var near_widen: float = 1.25
@export var near_widen_radius: float = 3.0
## Within `near_fill_radius.x` (m) of the camera the density mask counts `near_fill` x (fading back to
## 1 by `.y`), so thin patches fill in underfoot. Same instance lattice: no extra draw cost on any preset.
@export var near_fill: float = 1.6
@export var near_fill_radius: Vector2 = Vector2(4.0, 9.0)
## Blade specular (low: a strong sheen washed sunlit meadow tips out to cream).
@export_range(0.0, 1.0, 0.05) var blade_specular: float = 0.12
