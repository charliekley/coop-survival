class_name GatherConfig
extends Resource
## Tunables for resource nodes. Loaded from data/config/gathering.tres by the GatherService.

## Max distance (m) between the hitting player and the node.
@export var max_hit_distance: float = 5.0
## Server-side minimum seconds between two hits by the same player (anti-macro).
@export var min_hit_interval_s: float = 0.12
## The host also holds each tool to its own `use_interval`, times this (clocks and frames jitter) ...
@export_range(0.1, 1.0, 0.05) var swing_pace_tolerance: float = 0.8
## ... while swings that the network delivered late may arrive this far (s) ahead of that pace.
@export var swing_burst_s: float = 0.7
## Hit multiplier of a knife against `placement == "flora"` nodes.
@export var knife_flora_multiplier: int = 2
@export var knife_tool_kind: String = "knife"
## ItemDef.stats key: hits dealt per swing to nodes that need this tool (mining drill = 2).
@export var gather_power_stat: String = "gather_power"
@export var flora_placement: String = "flora"
## No node is generated closer than this to the escape pod (m).
@export var pod_exclusion_radius: float = 6.0
## Minimum spacing between two nodes (m).
@export var min_node_spacing: float = 2.5
## Nodes stay this far from the edge of the playable square (m).
@export var world_margin: float = 40.0
## Attempts to find a valid position per node before giving up on it.
@export var placement_attempts: int = 24
## Biome-limited rules get this many times more attempts (their biome covers only part of the map).
@export var biome_attempts_mult: int = 4
## Nodes inside a landmark are moved out to this fraction of its clear radius (NodePlacer.push_out_of).
@export var landmark_keepout: float = 0.8
## Seed salt so node placement differs from other seeded systems.
@export var seed_salt: int = 7919
## The first this many rules share one RNG (the original placement); later rules each get their own
## (NodePlacer.generate), so new rules never move older nodes.
@export var shared_rng_rules: int = 27
## Distance (m) over which NodePlacer measures slope for NodeSpawnRule.max_normal_y.
@export var slope_probe: float = 1.5
## Nodes keep this far (m) from each thermal vent (pushed out like landmark keep-outs).
@export var vent_keepout: float = 2.2
## Prompt shown for each tool kind (and "" = hands); `placement_prompts` overrides by placement.
@export var tool_prompts: Dictionary = {"pickaxe": "Mine", "axe": "Chop", "knife": "Cut", "": "Harvest"}
@export var placement_prompts: Dictionary = {"debris": "Salvage", "flora": "Harvest", "cave": "Mine", "relic": "Pick up", "cache": "Open"}
## Seconds of the client-side hit "punch" animation.
@export var punch_duration_s: float = 0.16
@export var punch_scale: float = 0.86
@export var rules: Array[NodeSpawnRule] = []
@export_group("Models")
## Blender models (tools/blender/nodes.py): `<model_dir><node id>.glb`, meshes V0, V1, ... = variants.
## Node ids without a model keep the procedural look (NodeVisuals).
@export_dir var model_dir: String = "res://assets/models/nodes/"
## Minimum bioluminescence of a model's glow-masked parts by day (0..1); the night glow adds on top.
@export var model_glow_floor: Dictionary = {"glow_crystal_node": 0.8, "mender_frond": 0.5, "water_bulb_plant": 0.35,
		"resin_pod": 0.3, "copper_vein": 0.3, "iron_vein": 0.2, "magmatite_vein": 0.75, "tender_relic_node": 0.6,
		"lumen_cap_patch": 0.03, "umbral_vein": 0.25, "quartz_outcrop": 0.12, "spore_shroom": 0.1}
@export var model_glow_floor_default: float = 0.1
## Extra flora-shader uniforms per node model, e.g. glow_energy (emission strength, default 1), face_glow
## (how much faces turned to the camera keep; the rest shows at the silhouette) and emission_saturation.
## Lumen caps are the grove's night lamps: brighter, deeper teal and lit through, never neon white.
@export var model_shader_params: Dictionary = {
	"lumen_cap_patch": {"glow_energy": 2.2, "face_glow": 0.6, "emission_saturation": 2.2},
}
## Node models with authored line detail (UV.y) and soft, light-scattering tissue (flora.gdshader).
@export var model_plants: PackedStringArray = PackedStringArray(["fiber_plant", "water_bulb_plant", "resin_pod",
		"mender_frond", "spore_shroom", "lumen_cap_patch"])
## Surface roughness of node models (wet bulbs and crystals shine; stone is matte).
@export var model_roughness: Dictionary = {"glow_crystal_node": 0.2, "water_bulb_plant": 0.15, "resin_pod": 0.25,
		"copper_vein": 0.55, "crash_debris": 0.45, "quartz_outcrop": 0.15, "titanium_seam": 0.45, "magmatite_vein": 0.65,
		"lithium_salt_crust": 0.4, "umbral_vein": 0.45, "tender_relic_node": 0.6}
@export var model_roughness_default: float = 0.8
@export_group("Draw distance")
## Node visuals stop drawing beyond this distance (m) per placement, times the graphics preset's
## flora_visibility (GameEnvironment.graphics_applied). Collision and interaction are unaffected.
@export var draw_distance: Dictionary = {"flora": 90.0, "rock": 140.0, "debris": 180.0, "ore": 180.0, "cave": 140.0, "relic": 120.0, "cache": 220.0}
@export var draw_distance_default: float = 160.0
## Stones swap to their simple far mesh beyond this (m, times the preset's flora_visibility).
@export var far_model_distance: float = 24.0
## Placements whose visuals cast shadows (small plants do not: shadows double their draw cost).
@export var shadow_placements: PackedStringArray = PackedStringArray(["debris", "ore", "cave", "rock"])
