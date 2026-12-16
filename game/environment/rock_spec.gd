class_name RockSpec
extends Resource
## One kind of rock formation scattered by RockScatter (data lives in `environment_config.tres`).
## Models come from tools/blender/rocks.py (or flora.py for boulders): a .glb whose meshes are the
## variants, origin on the ground.

## FIELD: clusters on open ground. CLIFF: embedded in steep terrain faces, facing downhill.
## SCREE: at the foot of steep faces. LANDMARK: rare big pieces (arches) on open ground.
enum Placement { FIELD, CLIFF, SCREE, LANDMARK }
## NONE: decoration only (drawn per graphics preset, clients only). CONVEX: one hull per variant.
## TRIMESH: exact triangles (arches you can walk under).
enum CollisionKind { NONE, CONVEX, TRIMESH }

@export var id: String = ""
@export_file("*.glb") var mesh_path: String = ""
@export var placement: Placement = Placement.FIELD
## Placement attempts (cluster centres) per 10 000 m^2 at biome density 1.
@export var density_per_10k_m2: float = 1.0
## Density multiplier in each biome (meadow, grove, badlands, barrens), blended by BiomeMap weights.
@export var biome_density: Vector4 = Vector4.ONE
## Rocks per cluster (min, max) and how far (meters) they spread from its centre.
@export var cluster_count: Vector2i = Vector2i(1, 1)
@export var cluster_radius: float = 0.0
@export var scale_range: Vector2 = Vector2(0.8, 1.2)
## Ground slope band, as surface normal Y (1 = flat): FIELD/SCREE/LANDMARK need at least `min_normal_y`;
## CLIFF needs at most `max_normal_y` (steep).
@export_range(0.0, 1.0, 0.01) var min_normal_y: float = 0.75
@export_range(0.0, 1.0, 0.01) var max_normal_y: float = 1.0
## SCREE only: a face at most `max_normal_y` steep must lie this far (meters) uphill.
@export var cliff_reach: float = 4.0
## Sunk into the ground by this fraction of the instance scale (hides the base on slopes).
@export var sink: float = 0.1
## Random tilt (degrees) around a horizontal axis.
@export var max_tilt_deg: float = 0.0
@export var collision: CollisionKind = CollisionKind.CONVEX
## Fully visible out to this distance (meters) at flora_visibility 1.0.
@export var visibility_range: float = 300.0
@export var cast_shadow: bool = true
## Extra clearance (meters) kept from POIs and footpaths, on top of the rock's own radius.
@export var clear_margin: float = 2.0
## Rough footprint radius (meters) at scale 1, for clearances and the gameplay keep-out zones.
@export var footprint_radius: float = 1.5
