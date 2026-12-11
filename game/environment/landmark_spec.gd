class_name LandmarkSpec
extends Resource
## One exploration landmark (data lives in `environment_config.tres`). GameEnvironment places it from
## the world seed in its biome and exposes it as a POI (`get_poi(id)`); LandmarkBuilder builds it.

enum Kind {
	STRUCTURE,     ## a single Blender model (ancient ruin, fossil)
	GEYSER_FIELD,  ## several geyser models with vapour plumes
	POOL,          ## a glowing pool: a basin in the terrain, a rim model and luminous water
	LOST_POD,      ## a second escape pod, crashed and half buried
}

## POI id (get_poi) and save-independent identity: never rename once shipped.
@export var id: String = ""
@export var kind: Kind = Kind.STRUCTURE
## BiomeMap id the landmark must stand in ("" = anywhere).
@export var biome: String = ""
## Distance band (meters) from the crash site it is placed in.
@export var crash_distance: Vector2 = Vector2(120.0, 240.0)
## Kept at least this far from every other POI and landmark.
@export var min_poi_distance: float = 70.0
## Terrain pad: flat within flat_radius, blending out over flat_blend (0 = keep the natural ground).
@export var flat_radius: float = 0.0
@export var flat_blend: float = 12.0
## Pad height below the natural ground (a basin, e.g. for the pool; negative = a low mound).
@export var pad_depth: float = 0.0
## Placement prefers spots where the ground within flat_radius + flat_blend rises at most this far (m)
## above the spot, so a low landmark is not hidden in a hollow from afar (0 = any spot).
@export var max_surround_rise: float = 0.0
## Flora and boulders keep this far away.
@export var clear_radius: float = 12.0
@export_file("*.glb") var model_path: String = ""
## Model scale and how far (meters) it is sunk into the ground.
@export var model_scale: float = 1.0
@export var model_sink: float = 0.0
## Minimum glow of the model's light seams by day (the night glow adds on top).
@export_range(0.0, 1.0, 0.05) var glow_floor: float = 0.5
## Collision from the model's triangles (physics layer 1, also headless).
@export var solid: bool = true
@export_group("Light")
@export var light_color: Color = Color(0.3, 1.0, 0.9)
@export var light_energy: float = 0.0
@export var light_range: float = 12.0
@export var light_height: float = 2.0
@export_group("Field")
## GEYSER_FIELD: how many vents, spread within this radius.
@export var instances: int = 1
@export var spread: float = 0.0
## POOL: radius of the water surface and how far below the pad it sits.
@export var water_radius: float = 7.0
@export var water_level: float = 0.25
@export var water_color: Color = Color(0.35, 0.2, 0.9)
@export var water_glow: Color = Color(0.4, 1.0, 0.9)
