class_name EnvironmentConfig
extends Resource
## Every terrain / POI / scatter tunable of the environment (data: `environment_config.tres`).

@export_group("Terrain")
@export var world_size: float = 640.0
@export var cell_size: float = 2.0
@export var height_scale: float = 18.0
@export var height_frequency: float = 0.004
@export var height_octaves: int = 4
@export var detail_frequency: float = 0.03
@export var detail_amplitude: float = 1.2
## Terrain height of the flattened crash area.
@export var crash_flat_height: float = 0.5
## Fully flat within this radius of crash_site (must stay >= 25 m: the build area).
@export var crash_flat_radius: float = 30.0
@export var crash_flat_blend: float = 40.0
## Other POIs get a flat pad at their natural height.
@export var poi_flat_radius: float = 12.0
@export var poi_flat_blend: float = 14.0
## The world edge is raised to keep players inside.
@export var rim_margin: float = 40.0
@export var rim_strength: float = 0.05
## The raised edge is broken into ridges: rise multiplied by 1 +- this (ridged noise) ...
@export var rim_crag: float = 0.6
## ... at this noise frequency (1/m).
@export var rim_crag_frequency: float = 0.012
@export_group("Terrain mesh")
@export var chunks_per_side: int = 8
## Cells between sampled vertices of the distant LOD (relative to cell_size).
@export var lod_step: int = 4
## Distance at which a chunk swaps to its low-detail mesh (meters).
@export var lod_distance: float = 140.0
@export var skirt_depth: float = 3.0
@export var path_width: float = 3.0
@export_group("POIs")
@export var pod_offset: Vector3 = Vector3(6.0, 0.0, 4.0)
## Breathable air round the pod: the whole cabin (inner wall ~2.4 m from the centre) plus the ramp.
@export var pod_air_radius: float = 6.0
## Escape pod model (tools/blender/pod.py: FLOOR_Z, LINER): cabin floor height above the ground at the
## pod origin, and the inner wall's distance from the centre. The hatch faces the crash site.
@export_file("*.glb") var pod_model: String = "res://assets/models/props/escape_pod.glb"
@export var pod_floor_height: float = 0.45
@export var pod_inner_radius: float = 2.42
## Players (re)spawn inside the pod, this far from its centre toward the hatch, this high above the floor.
@export var pod_spawn_inset: float = 0.9
@export var pod_spawn_lift: float = 0.1
## Crash-site debris keeps this far from the pod centre (the hull and its ramp end ~4.7 m out).
@export var pod_clear_radius: float = 6.0
## Areas (x, z, width, depth) in which each POI is placed (seeded).
@export var grove_area: Rect2 = Rect2(-120.0, 40.0, 60.0, 70.0)
@export var ore_field_area: Rect2 = Rect2(60.0, -120.0, 80.0, 70.0)
@export var cave_area: Rect2 = Rect2(-180.0, -160.0, 60.0, 60.0)
@export var artifact_area: Rect2 = Rect2(120.0, 80.0, 80.0, 80.0)
## Second wreck: the separated aft section, a long trek from the crash (tethers/tanks needed).
@export var aft_area: Rect2 = Rect2(-50.0, -215.0, 100.0, 35.0)
@export var aft_flat_radius: float = 18.0
@export var aft_clear_radius: float = 14.0
## The aft section's leaking life support keeps a small air pocket in front of the hull.
@export var aft_air_radius: float = 7.0
@export var aft_air_offset: Vector3 = Vector3(0.0, 0.0, 1.0)
@export var grove_radius: float = 45.0
@export var artifact_clear_radius: float = 3.0
@export var artifact_stone_count: int = 9
@export var artifact_ring_radius: float = 5.5
@export var cave_rock_count: int = 12
@export var cave_ring_radius: float = 8.0
@export var wreck_panel_count: int = 14
@export_group("Scatter")
@export var flora_cell_size: float = 80.0
@export var flora: Array[FloraSpec] = []
@export var big_rock_count: int = 40
@export var big_rock_scale: Vector2 = Vector2(1.5, 4.5)
@export var biome_frequency: float = 0.006
## Small scatter pebbles: neutral stone (underside -> top) ...
@export var pebble_color_bottom: Color = Color(0.2, 0.2, 0.23)
@export var pebble_color_top: Color = Color(0.5, 0.5, 0.54)
## ... tinted per instance by the biome they lie in (meadow, grove, badlands, barrens).
@export var pebble_biome_tints: PackedColorArray = PackedColorArray([Color(0.8, 0.9, 0.95), Color(0.7, 0.6, 0.85), Color(1.0, 0.72, 0.5), Color(0.92, 0.9, 1.0)])
@export_group("Biomes")
## Score bonus a biome gets near its home POI (grove, ore field, cave; meadow = crash site).
@export var biome_home_bonus: float = 0.45
@export var biome_home_radius: float = 110.0
## Within this distance of its home POI a biome always wins (the crash site stays meadow: >= 70).
@export var biome_core_radius: float = 70.0
## How far (meters) noise pushes the home-region borders in and out.
@export var biome_border_warp: float = 30.0
## Where the cores of two home POIs overlap, the nearer home owns the core; this is the blend width
## (meters) of that hand-over along the line halfway between them.
@export var biome_core_margin: float = 12.0
## Extra score for meadow everywhere (the default ground).
@export var biome_meadow_bias: float = 0.05
## Higher = crisper borders between biomes.
@export var biome_sharpness: float = 8.0
## Margin kept free of flora/rocks around POIs (added to their radii).
@export var clear_margin: float = 4.0
@export_group("Landmarks")
## Exploration landmarks, placed in this order (append new ones at the END so older worlds keep theirs).
@export var landmarks: Array[LandmarkSpec] = []
@export var landmark_seed_salt: int = 4243
## Candidate spots tried per landmark; the one deepest in its biome wins ...
@export var landmark_attempts: int = 160
## ... or the first that is at least this deep (biome weight 0..1).
@export var landmark_biome_accept: float = 0.95
