class_name BuildConfig
extends Resource
## Tunables for the building system (data/config/building.tres).

## Emission of the tether heads and glow lamp crystals.
const TETHER_GLOW := 1.0
const LAMP_GLOW := 0.9
## Share of its colour a lit crystal or line also reflects: pale glass that glows as well went white in the sun.
const GLOW_PAINT := 0.4
const DEFAULT_PATH: String = "res://data/config/building.tres"

# --- Grid ---
@export var grid_size: float = 4.0
@export var level_height: float = 3.0
@export var max_levels: int = 8
## How far (XZ, m) another foundation may be to donate its height to a new foundation / level base.
@export var neighbor_range: float = 4.5
## Foundation top surface above the terrain height at its center.
@export var foundation_terrain_offset: float = 0.15
@export var grid_rotate_step_deg: float = 90.0
@export var free_rotate_step_deg: float = 15.0

# --- Piece groups (content ids) ---
@export var foundation_pieces: PackedStringArray = PackedStringArray(["foundation", "tri_foundation"])
## Floors and roofs: share a slot per level and start at level 1.
@export var deck_pieces: PackedStringArray = PackedStringArray(["floor", "roof", "skylight", "tri_floor", "tri_roof"])
@export var deck_min_level: int = 1
@export var wall_pieces: PackedStringArray = PackedStringArray(["wall", "door_wall", "sensor_door", "airlock", "window_wall", "panorama",
	"angled_wall", "angled_door_wall", "angled_window_wall", "railing", "angled_railing", "partition", "partition_door", "divider"])
## Triangular tiles: half a cell, cut along its diagonal. A cell holds one, or two that face each other.
@export var half_tile_pieces: PackedStringArray = PackedStringArray(["tri_foundation", "tri_floor", "tri_roof"])
## Edge pieces that run along a cell's diagonal and close the long side of a triangular tile.
@export var diagonal_pieces: PackedStringArray = PackedStringArray(["angled_wall", "angled_door_wall", "angled_window_wall", "angled_railing"])
## Interior pieces: they also snap to the middle of a cell, along the way they are turned.
@export var partition_pieces: PackedStringArray = PackedStringArray(["partition", "partition_door", "divider"])
## Pieces that only make sense standing on a foundation, floor or roof.
@export var floor_bound_pieces: PackedStringArray = PackedStringArray(["railing", "angled_railing", "partition", "partition_door", "divider"])
## How much closer (m) a line across the way a partition is turned must be before it wins the snap.
@export var partition_turn_bias: float = 0.6
## Pieces counting as "floor below" / "roof above" for shelter and air.
## Plants this far (m) below to above a floor's origin are hidden under it.
@export var floor_cover_range: Vector2 = Vector2(-2.0, 0.3)
@export var shelter_floor_pieces: PackedStringArray = PackedStringArray(["foundation", "floor", "tri_foundation", "tri_floor"])
@export var shelter_roof_pieces: PackedStringArray = PackedStringArray(["roof", "floor", "skylight", "tri_roof", "tri_floor"])
@export var shelter_below_range: float = 3.5
@export var shelter_above_range: float = 4.5
@export var shelter_level_tolerance: float = 0.1

# --- Validation ---
@export var place_range: float = 8.0
@export var deconstruct_range: float = 8.0
## In-session grace period for the last paid placement.
@export var undo_seconds: float = 12.0
@export var door_interact_range: float = 6.0
@export var require_build_tool: bool = true
@export var build_tool_item: String = "build_tool"
## Shrink applied to overlap query boxes so touching pieces do not count as overlapping.
@export var overlap_margin: float = 0.05
@export var default_free_bounds: Vector3 = Vector3(1.0, 1.0, 1.0)

# --- Placement mode ---
@export var aim_range: float = 8.0
## Physics layers hit by the placement / deconstruct aim ray (world + structure).
@export_flags_3d_physics var aim_mask: int = 5
@export_flags_3d_physics var player_mask: int = 2
@export_flags_3d_physics var structure_mask: int = 4
@export var ghost_ok_color: Color = Color(0.2, 1.0, 0.35, 0.45)
@export var ghost_bad_color: Color = Color(1.0, 0.2, 0.15, 0.45)

# --- Piece dimensions ---
@export var foundation_thickness: float = 0.5
@export var foundation_skirt_depth: float = 0.52
@export var floor_thickness: float = 0.2
@export var roof_thickness: float = 0.3
@export var wall_thickness: float = 0.25
@export var door_width: float = 1.4
@export var door_height: float = 2.4
@export var door_thickness: float = 0.12
## Window wall: glazed opening width and its bottom/top heights.
@export var window_width: float = 2.4
@export var window_sill_height: float = 1.0
@export var window_top_height: float = 2.4
@export var door_slide_time: float = 0.35
@export var ramp_thickness: float = 0.2
@export var railing_height: float = 1.05
@export var railing_thickness: float = 0.12
## A partition ends inside the deck above it (roofs are 0.3 m thick, floors 0.2 m).
@export var partition_height: float = 2.86
@export var partition_thickness: float = 0.12
@export var divider_height: float = 1.1
@export var divider_thickness: float = 0.16


# --- Oxygen tethers ---
@export var tether_piece_id: String = "o2_tether"
## Max distance between two linked tethers, and between a tether and a foundation anchor.
@export var tether_link_range: float = 12.0
## Max distance from the escape pod for the first tether of a chain.
@export var tether_pod_link_range: float = 14.0
## Pieces that act as air sources for tethers (a base).
@export var tether_anchor_pieces: PackedStringArray = PackedStringArray(["foundation", "tri_foundation"])
## Breathable radius around each active tether (3D distance from the pole base).
@export var tether_air_radius: float = 6.0
@export var tether_height: float = 1.6
@export var tether_pole_radius: float = 0.05
@export var tether_light_range: float = 3.0
@export var tether_link_color: Color = Color(0.35, 0.95, 1.0)
@export var tether_inactive_color: Color = Color(0.8, 0.25, 0.2)
@export var tether_line_segments: int = 8
# --- Escape pod fixtures ---
## Built-in pieces the host places inside the escape pod once per world (BuildService.server_fit_pod),
## in the pod frame (GameEnvironment.get_pod_transform: origin = cabin floor centre, +Z = out of the
## hatch). Each: {"piece": id, "angle_deg": bearing from the hatch round the cabin (the model's wall
## faces sit every 36 degrees), "distance": from the centre (m), "yaw_deg": turn from facing the centre,
## optional "contents": {item id: count} stocked into its container once, when the world is new}.
@export var pod_fixtures: Array[Dictionary] = [
	{"piece": "pod_workbench", "angle_deg": 180.0, "distance": 2.09, "yaw_deg": 0.0},
	{"piece": "pod_locker", "angle_deg": 216.0, "distance": 2.14, "yaw_deg": 0.0,
		"contents": {"ration_bar": 2, "water_pouch": 1}},
	{"piece": "pod_bunk", "angle_deg": 108.0, "distance": 1.67, "yaw_deg": -90.0},
]
## Owner key recorded on pod fixtures.
@export var pod_owner: String = "pod"
# --- Glow lamps ---
@export var lamp_piece_id: String = "glow_lamp"
## Lit radius: night predators won't enter it or attack players inside it.
@export var lamp_radius: float = 9.0
@export var lamp_height: float = 1.3
@export var lamp_color: Color = Color(0.55, 1.0, 0.75)
@export var lamp_energy: float = 2.5
# --- Beacons ---
@export var beacon_piece_id: String = "beacon"
@export var beacon_height: float = 2.2
@export var beacon_pole_radius: float = 0.06
@export var beacon_beam_radius: float = 0.18
@export var beacon_beam_height: float = 40.0
@export var beacon_beam_alpha: float = 0.35
@export var tether_line_sag: float = 0.35
## Contents of a removed crate/machine with no one to receive them spill this high above it (m).
@export var rescue_drop_lift: float = 0.6

var _glow_materials: Dictionary = {}


## Length of an edge piece: a cell's side, or its diagonal.
func edge_span(diagonal: bool) -> float:
	return grid_size * sqrt(2.0) if diagonal else grid_size


static func load_default() -> BuildConfig:
	var c := load(DEFAULT_PATH) as BuildConfig
	return c if c != null else BuildConfig.new()


## Lamp material of a tether head, shared by every tether in the same state.
func tether_material(active: bool) -> StandardMaterial3D:
	return _glow_material("tether_on" if active else "tether_off",
		tether_link_color if active else tether_inactive_color, TETHER_GLOW)


## The glow lamps' crystal, shared by every lamp.
func lamp_material() -> StandardMaterial3D:
	return _glow_material("lamp", lamp_color, LAMP_GLOW)


func _glow_material(key: String, color: Color, energy: float) -> StandardMaterial3D:
	if _glow_materials.has(key):
		return _glow_materials[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color.r * GLOW_PAINT, color.g * GLOW_PAINT, color.b * GLOW_PAINT)
	m.roughness = 0.3
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	_glow_materials[key] = m
	return m
