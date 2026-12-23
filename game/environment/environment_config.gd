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
@export_group("Mountain foot")
## Terrain version 5+: the raised edge is the foot of the mountains (GameEnvironment._mountain_foot). All
## distances are metres outward from where the playable ground ends, `rim_margin` in from the edge.
## Loose rock piled at the foot: how steep it gets (rise per metre) and over how many metres it steepens.
@export var foot_scree_slope: float = 0.55
@export var foot_scree_ease: float = 12.0
## The rock face starts this far out: on a buttress (x) and in a gully (y).
@export var foot_face_start: Vector2 = Vector2(7.0, 19.0)
## The face: how high it is (lowest, highest) and over how many metres it rises. This is what nobody can
## climb, so height / width must stay well above 1.6 (58 degrees) for both.
@export var foot_face_height: Vector2 = Vector2(25.0, 42.0)
@export var foot_face_width: Vector2 = Vector2(9.0, 12.0)
## Above the face the ground goes on rising by this much per metre (gully, buttress).
@export var foot_shoulder_slope: Vector2 = Vector2(0.35, 1.3)
## Buttresses and gullies: noise frequency (1/m), and how far (m) they are bent sideways.
@export var foot_spur_frequency: float = 0.017
@export var foot_spur_bend: float = 14.0
## Height and roughness vary along the wall at this frequency.
@export var foot_swell_frequency: float = 0.007
## Broken rock: how far (m) it moves the face in and out, and its own height (m).
@export var foot_crag: float = 5.0
@export var foot_rubble: float = 1.6
## The broken rock runs out over this many metres before the edge of the map.
@export var foot_settle: float = 9.0
@export var foot_rubble_frequency: float = 0.06
## The inner landforms run out over this many metres.
@export var foot_landform_fade: float = 16.0
## Height and thickness (m) of the invisible wall on the very edge of the map, for thruster packs and
## anything players may build against the rock.
@export var edge_guard: Vector2 = Vector2(700.0, 8.0)
@export_group("Terrain features")
## Landforms layered over the base noise (terrain version >= 2; see GameEnvironment.get_height). Vector4
## amplitudes are per biome (meadow, grove, badlands, barrens), blended by the biome weights.
## Soft rolling hills (meters, +-) ...
@export var hill_amplitude: Vector4 = Vector4(6.0, 2.5, 2.5, 3.5)
@export var hill_frequency: float = 0.011
## ... long ridges (ridged noise, meters of rise) ...
@export var ridge_amplitude: Vector4 = Vector4(5.0, 1.0, 3.0, 9.0)
@export var ridge_frequency: float = 0.007
## ... mesas / plateaus: where their noise passes `mesa_threshold` the ground steps up this many meters
## in `mesa_tiers` terraces. The edge is `mesa_edge.x` (sheer cliff) .. `mesa_edge.y` (walkable ramp)
## noise units wide, chosen by a second noise squared (so most edges are cliffs, some are ramps up).
@export var mesa_height: Vector4 = Vector4(6.0, 0.0, 14.0, 8.0)
@export var mesa_frequency: float = 0.0085
@export var mesa_threshold: float = 0.12
@export var mesa_edge: Vector2 = Vector2(0.04, 0.7)
@export var mesa_ramp_frequency: float = 0.012
@export var mesa_tiers: int = 2
## Terrace step sharpness at cliff edges .. at ramps (0.5 = no steps).
@export var mesa_step_softness: Vector2 = Vector2(0.12, 0.5)
## Terrain version 4+ shapes each mesa tier by distance (meters) in from its own noise contour instead of
## by noise value, so every tier is a flat plateau with a crisp rim: tier k starts where the mesa noise
## passes `mesa_threshold + k * mesa_tier_step` and rises over `mesa_cliff_width.x` (sheer cliff) ..
## `.y` (walkable ramp) meters, chosen by the ramp noise as above. Small mesas just get fewer tiers.
@export var mesa_cliff_width: Vector2 = Vector2(5.0, 40.0)
@export var mesa_tier_step: float = 0.08
## Cliff profile: 0 = straight slope, higher = a talus-like foot and a steeper, sharper rim (< 2).
@export_range(0.0, 1.9, 0.05) var mesa_rim_profile: float = 0.6
## Distance from the contour = noise above the threshold / noise gradient (sampled this many meters
## apart), the gradient floored at `mesa_min_gradient` per meter (no spikes on tiny noise peaks).
@export var mesa_gradient_step: float = 1.0
@export var mesa_min_gradient: float = 0.006
## Share of the hills and ridges flattened out on plateau tops (flat tops, not domes).
@export_range(0.0, 1.0, 0.05) var mesa_top_calm: float = 0.8
## ... canyons / ravines: flat-floored cuts this deep (meters) along the zero line of a noise, `canyon_width`
## (inner, outer) noise units wide. A gate noise fades them out in places, which leaves crossings.
@export var canyon_depth: Vector4 = Vector4(4.0, 0.0, 10.0, 6.0)
@export var canyon_frequency: float = 0.0045
@export var canyon_width: Vector2 = Vector2(0.05, 0.1)
@export var canyon_gate_frequency: float = 0.006
## Gate noise band over which a canyon fades in (below x: no canyon, a crossing; above y: full depth).
@export var canyon_gate: Vector2 = Vector2(-0.15, 0.2)
## ... hummocks: small round mounds (meters) ...
@export var hummock_amplitude: Vector4 = Vector4(0.5, 2.2, 0.3, 0.4)
@export var hummock_frequency: float = 0.06
## ... and jagged outcrops: sharp ridged spikes (meters) where a patch noise passes `jag_patch`.
@export var jag_amplitude: Vector4 = Vector4(0.0, 0.0, 1.5, 5.0)
@export var jag_frequency: float = 0.035
@export var jag_threshold: float = 0.6
@export var jag_patch_frequency: float = 0.015
@export var jag_patch: Vector2 = Vector2(0.1, 0.4)
## Features fade out (meters) around POIs / landmarks (beyond their pad or clearing) and footpaths,
## so those stay on calm, walkable ground: zero within x, full beyond y.
@export var feature_poi_blend: Vector2 = Vector2(6.0, 34.0)
@export var feature_path_blend: Vector2 = Vector2(5.0, 22.0)
## Biome weights used by the features are cached on a grid of this cell size (meters) and interpolated.
@export var feature_biome_cell: float = 8.0
@export_group("Terrain mesh")
@export var chunks_per_side: int = 8
## Cells between sampled vertices of the distant LOD (relative to cell_size).
@export var lod_step: int = 4
## The same for the chunks on the raised edge: its walls are seen from everywhere.
@export var edge_lod_step: int = 2
## Distance at which a chunk swaps to its low-detail mesh (meters).
@export var lod_distance: float = 140.0
@export var skirt_depth: float = 3.0
## Width (m) of the invisible routes from the crash site to the POIs (kept gentle and free of rocks).
@export var path_width: float = 3.0
## Share of small flora kept on a route's centre line (rising to all of it at its edge): slightly sparser.
@export_range(0.0, 1.0, 0.05) var route_flora_keep: float = 0.7
@export_group("POIs")
@export var pod_offset: Vector3 = Vector3(6.0, 0.0, 4.0)
## Breathable air round the pod: the whole cabin (inner wall ~2.4 m from the centre) plus the ramp.
@export var pod_air_radius: float = 6.0
## Escape pod model (tools/blender/pod.py: FLOOR_Z, LINER): cabin floor height above the ground at the
## pod origin, and the inner wall's distance from the centre. The hatch faces the crash site.
@export_file("*.glb") var pod_model: String = "res://assets/models/props/escape_pod.glb"
@export var pod_floor_height: float = 0.45
@export var pod_inner_radius: float = 2.42
## The cabin counts as shelter from this far below its floor (creatures stand on the ground under it) to
## this far above it.
@export var pod_shelter_height: Vector2 = Vector2(-1.5, 2.6)
## Players (re)spawn inside the pod, this far from its centre toward the hatch, this high above the floor.
@export var pod_spawn_inset: float = 0.9
@export var pod_spawn_lift: float = 0.1
## Crash-site debris keeps this far from the pod centre (the hull and its ramp end ~4.7 m out).
@export var pod_clear_radius: float = 6.0
## Crash landing (terrain version 3+, GameEnvironment._pod_crater): the pod came in along its +X side
## (pod frame), skidded, and stopped rolled onto its leading (-X) side, this many degrees about the hatch
## axis. tools/blender/pod.py (TILT_DEG, crater()) mirrors these numbers to sit its soil heaps and ramp.
@export var pod_tilt_deg: float = 9.0
## Ground under the pod: a plane through the pod centre this far below the pad, tilted with the pod,
## within the inner radius and blended back to the pad by the outer one.
@export var pod_crater_depth: float = 0.35
@export var pod_crater_radius: Vector2 = Vector2(3.0, 5.5)
## Skid furrow behind the pod (+X): length, depth at the pod end, trench half-width at the pod end
## (it narrows to `pod_furrow_taper` of that at the far end), and the soil berms along its edges
## (height, width).
@export var pod_furrow_length: float = 24.0
@export var pod_furrow_depth: float = 0.55
@export var pod_furrow_width: float = 3.2
@export var pod_furrow_taper: float = 0.6
## The furrow fades in between these distances behind the pod centre (keeps the hatch side clear).
@export var pod_furrow_start: Vector2 = Vector2(1.5, 4.5)
@export var pod_furrow_berm: Vector2 = Vector2(0.45, 2.4)
## Soil bulldozed ahead of the pod (-X): crescent height, distance from the centre, half-width.
@export var pod_bow_berm: Vector3 = Vector3(0.8, 7.0, 2.5)
## Lumpiness of the ploughed soil (m) and its noise scale (multiplies the detail noise frequency).
@export var pod_crater_roughness: float = 0.12
@export var pod_crater_roughness_scale: float = 6.0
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
@export_group("Rock formations")
## Boulder fields, outcrops, cliff dressing, scree, slabs and arches (RockScatter; terrain version >= 2).
@export var rocks: Array[RockSpec] = []
## Rocks are batched per square cell of this size (meters) so visibility ranges cull whole patches.
@export var rock_cell_size: float = 64.0
@export var rock_seed_salt: int = 7717
## Rock tint per biome (meadow, grove, badlands, barrens), multiplied into the neutral model colours.
@export var rock_biome_tints: PackedColorArray = PackedColorArray([Color(0.72, 0.8, 0.9), Color(0.55, 0.45, 0.7), Color(1.35, 0.7, 0.4), Color(0.9, 0.88, 1.05)])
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
## Higher = crisper borders between biomes (gameplay weights: get_biome, landforms, resources).
@export var biome_sharpness: float = 8.0
## Visual blend weights (get_biome_blend: ground colour, flora mix): the gameplay weights blurred over
## about this many meters (transition band width), on a cached grid of `biome_blend_cell` meters.
@export var biome_blend_radius: float = 34.0
@export var biome_blend_cell: float = 6.0
## Domain warp (meters) of the position the visual blend is sampled at, so borders meander and interlock.
@export var biome_blend_warp: float = 18.0
@export var biome_blend_warp_frequency: float = 0.02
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
