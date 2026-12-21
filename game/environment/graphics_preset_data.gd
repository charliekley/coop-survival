class_name GraphicsPresetData
extends Resource
## One graphics quality level. Files: `presets/low.tres`, `medium.tres`, `high.tres`.

@export var id: String = "medium"
@export_group("Shadows")
@export var directional_shadow_size: int = 4096
@export var positional_shadow_atlas_size: int = 2048
@export var shadow_max_distance: float = 120.0
@export var moon_shadows: bool = false
## RenderingServer.ShadowQuality value for soft shadow filtering.
@export var soft_shadow_quality: int = 2
## Sun/moon cascades: 1 (orthogonal), 2 or 4 splits. Every split re-draws the shadow casters.
@export_enum("1:1", "2:2", "4:4") var shadow_splits: int = 4
## Large flora (trees, giant mushrooms, spires) casts shadows (small flora never does).
@export var flora_shadows: bool = true
## Shadows from fixed lamps such as the pod's work light. The flashlight keeps its own.
@export var local_shadows: bool = true
@export_group("Screen space")
@export var ssao: bool = true
## SSAO quality (RenderingServer.EnvironmentSSAOQuality) and half-resolution buffer.
@export_range(0, 4) var ssao_quality: int = 2
@export var ssao_half_size: bool = true
@export var ssil: bool = false
@export var glow: bool = true
@export_group("Global illumination and fog")
@export var sdfgi: bool = false
@export var sdfgi_cascades: int = 4
@export var volumetric_fog: bool = true
@export var volumetric_fog_length: float = 80.0
## Froxel grid of the volumetric fog (width/height and depth); cost scales with their product.
@export var volumetric_fog_size: int = 64
@export var volumetric_fog_depth: int = 64
@export_group("Sky")
## Twinkling stars use TIME, which makes Godot re-filter the sky radiance map every frame. Off = a
## static sky shader whose radiance map only updates when the time of day moves `sky_update_step`.
@export var sky_twinkle: bool = true
## Sky.RadianceSize (0 = 32 px .. 3 = 256 px) of the sky reflection / ambient cubemap.
@export_range(0, 6) var sky_radiance_size: int = 3
## Time of day (0..1) the sky shader waits between updates (each one re-filters the radiance map).
@export var sky_update_step: float = 0.0002
@export_group("World detail")
## Multiplier on every flora density (0..1).
@export_range(0.0, 1.0, 0.05) var flora_density: float = 0.7
## Fraction of weather particles (storm dust) to draw.
@export_range(0.0, 1.0, 0.05) var particle_density: float = 1.0
## Multiplier on flora visibility ranges (also scales resource node draw distances).
@export var flora_visibility: float = 1.0
## Flora patches dither out over the last fraction of their visibility range instead of popping.
@export_range(0.0, 0.5, 0.01) var flora_fade: float = 0.0
## Ground cover (GrassField): share of the full clump density (0 = no grass), how far around the camera
## it grows (m), and whether the near grass casts shadows.
@export_range(0.0, 1.0, 0.05) var grass_density: float = 0.7
@export var grass_radius: float = 32.0
@export var grass_shadows: bool = false
## Small decor (debris, crystals, scannable props, log pickups, creatures) stops drawing beyond its
## bounding radius times this many metres (DetailCulling); 0 = never culled by size.
@export var detail_range_per_metre: float = 0.0
## Nearest and furthest size-based draw distances (anything that would pass the max stays unlimited).
@export var detail_range_min: float = 30.0
@export var detail_range_max: float = 400.0
## Harvestable resource nodes cast shadows (rocks, ore, debris; small plants never do).
@export var node_shadows: bool = true
## Viewport.mesh_lod_threshold: higher switches imported models to coarser LODs sooner.
@export var mesh_lod_threshold: float = 1.0
@export var terrain_lod_distance: float = 140.0
## Share of decoration-only rocks (scree) drawn; solid rock formations are always drawn.
@export_range(0.0, 1.0, 0.05) var rock_detail_density: float = 0.8
## Rock formations cast shadows.
@export var rock_shadows: bool = true
## Terrain shader bump mapping and crystal glints (off = flat-shaded ground, cheaper on integrated GPUs).
@export var terrain_detail: bool = true
@export_group("Image")
## Viewport.Scaling3DMode: 0 bilinear, 1 FSR, 2 FSR2. FSR2 needs a motion-vector pass (more draw calls)
## and heavy compute, so it is a poor fit for integrated GPUs; Low uses FSR 1.
@export var scaling_mode: int = 0
@export_range(0.25, 1.0, 0.01) var scaling_scale: float = 1.0
@export var taa: bool = false
## Viewport.MSAA value (0 = disabled).
@export var msaa_3d: int = 0
@export var fxaa: bool = false
