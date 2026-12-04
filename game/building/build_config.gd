class_name BuildConfig
extends Resource
## Tunables for the building system (data/config/building.tres).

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
@export var foundation_pieces: PackedStringArray = PackedStringArray(["foundation"])
## Floors and roofs: share a slot per level and start at level 1.
@export var deck_pieces: PackedStringArray = PackedStringArray(["floor", "roof"])
@export var deck_min_level: int = 1
@export var wall_pieces: PackedStringArray = PackedStringArray(["wall", "door_wall"])
## Pieces counting as "floor below" / "roof above" for shelter and air.
@export var shelter_floor_pieces: PackedStringArray = PackedStringArray(["foundation", "floor"])
@export var shelter_roof_pieces: PackedStringArray = PackedStringArray(["roof", "floor"])
@export var shelter_below_range: float = 3.5
@export var shelter_above_range: float = 4.5
@export var shelter_level_tolerance: float = 0.1

# --- Validation ---
@export var place_range: float = 8.0
@export var deconstruct_range: float = 8.0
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
@export var foundation_skirt_depth: float = 1.5
@export var floor_thickness: float = 0.2
@export var roof_thickness: float = 0.3
@export var wall_thickness: float = 0.25
@export var door_width: float = 1.4
@export var door_height: float = 2.4
@export var door_thickness: float = 0.12
@export var door_slide_time: float = 0.35
@export var ramp_thickness: float = 0.2


static func load_default() -> BuildConfig:
	var c := load(DEFAULT_PATH) as BuildConfig
	return c if c != null else BuildConfig.new()
