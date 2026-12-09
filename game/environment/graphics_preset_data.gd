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
@export_group("Screen space")
@export var ssao: bool = true
@export var ssil: bool = false
@export var glow: bool = true
@export_group("Global illumination and fog")
@export var sdfgi: bool = false
@export var sdfgi_cascades: int = 4
@export var volumetric_fog: bool = true
@export var volumetric_fog_length: float = 80.0
@export_group("World detail")
## Multiplier on every flora density (0..1).
@export_range(0.0, 1.0, 0.05) var flora_density: float = 0.7
## Fraction of weather particles (storm dust) to draw.
@export_range(0.0, 1.0, 0.05) var particle_density: float = 1.0
## Multiplier on flora visibility ranges.
@export var flora_visibility: float = 1.0
@export var terrain_lod_distance: float = 140.0
## Terrain shader bump mapping and crystal glints (off = flat-shaded ground, cheaper on integrated GPUs).
@export var terrain_detail: bool = true
@export_group("Image")
## Viewport.Scaling3DMode: 0 bilinear, 1 FSR, 2 FSR2.
@export var scaling_mode: int = 0
@export_range(0.25, 1.0, 0.01) var scaling_scale: float = 1.0
@export var taa: bool = false
## Viewport.MSAA value (0 = disabled).
@export var msaa_3d: int = 0
@export var fxaa: bool = false
