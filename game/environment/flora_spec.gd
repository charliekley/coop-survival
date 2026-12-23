class_name FloraSpec
extends Resource
## One kind of decorative scatter (flora, pebbles). Data lives in `environment_config.tres`.

enum Kind { BULB_TREE, RIBBON_GRASS, MUSHROOM, CORAL_FAN, GLOW_STALK, PEBBLE }

@export var id: String = ""
@export var kind: Kind = Kind.RIBBON_GRASS
## Average instances per 1000 m^2 at density 1.0.
@export var density_per_1000m2: float = 10.0
@export var scale_range: Vector2 = Vector2(0.8, 1.3)
## Terrain slope limit: surface normal Y must be at least this (1 = flat only).
@export_range(0.0, 1.0, 0.01) var min_normal_y: float = 0.75
## Allowed terrain height band (meters).
@export var height_range: Vector2 = Vector2(-100.0, 100.0)
## 0 = ignores the biome noise, 1 = only grows where the biome noise is high (inverted if negative).
@export_range(-1.0, 1.0, 0.05) var biome_bias: float = 0.0
## Density multiplier in each biome (meadow, grove, badlands, barrens), blended by BiomeMap weights.
@export var biome_density: Vector4 = Vector4.ONE
## Optional Blender model (tools/blender): a .glb whose meshes are the variants, in name order.
## Overrides `kind`. Vertex colour = albedo with glow in alpha, UV.x = sway weight (flora shader).
@export_file("*.glb") var mesh_path: String = ""
## Density multiplier inside the grove area (falls off with distance).
@export var grove_boost: float = 1.0
## Fully visible out to this distance (meters) at flora_visibility 1.0.
@export var visibility_range: float = 120.0
## Participates in the bioluminescent night glow.
@export var glows: bool = true
## Sway amplitude in the wind shader (meters at the tip).
@export var sway: float = 0.1
## Mesh variants per kind (each variant is a separate MultiMesh).
@export_range(1, 4) var variants: int = 1
@export var cast_shadow: bool = false
## Per-instance colour shift (0 = exact model colours). Procedural kinds use more.
@export_range(0.0, 1.0, 0.05) var hue_variation: float = 0.55
@export_range(0.0, 1.0, 0.05) var roughness: float = 0.65
## > 0: each instance gets a solid cylinder (meters, before instance scale) so players can't walk
## through trunks and spires. Client-side only, like all flora (players move client-side).
@export var collision_radius: float = 0.0
@export var collision_height: float = 0.0
@export_group("Grounding")
## How the plant meets the ground: its lowest `base_height` metres (before instance scale) take on the
## ground colour under it (`base_blend`, 0..1) and darken (`base_darken`, fake contact shadow).
@export var base_height: float = 0.35
@export_range(0.0, 1.0, 0.05) var base_blend: float = 0.55
@export_range(0.0, 1.0, 0.05) var base_darken: float = 0.4
## Sunk this far (m, times instance scale) into the ground, plus what its tilt lifts off the ground.
@export var sink: float = 0.06
## Footprint radius (m, times scale): a tilted base sinks sin(tilt) x this further so no edge floats.
@export var base_radius: float = 0.25
## Share of the terrain slope the plant leans with (0 = grows straight up, 1 = perpendicular to the ground).
@export_range(0.0, 1.0, 0.05) var tilt_follow: float = 0.5
## Extra random lean (degrees).
@export var tilt_jitter_deg: float = 6.0
## Random height stretch (+-fraction) on top of scale_range, so no two look cloned.
@export_range(0.0, 0.5, 0.01) var height_jitter: float = 0.15
## Grass tufts at the base (GrassConfig.flora_tuft_*): radius multiplier, 0 = none.
@export var base_tuft: float = 1.0
