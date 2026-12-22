class_name ViewmodelConfig
extends Resource
## First-person hands (Viewmodel) tunables and the item -> animation profile table
## (data/config/viewmodel.tres). An item resolves to a profile by, in order: its id, its tool kind at
## its tier or below ("pickaxe:2" = powered drills), its tool kind, its category name, then the default.

const DEFAULT_PATH := "res://data/config/viewmodel.tres"

@export var arms_model: String = "res://assets/models/player/fp_arms.glb"
@export var profiles: Array[ViewmodelProfile] = []
## item id -> profile id
@export var item_profiles: Dictionary = {}
## tool_kind ("pickaxe") or tool_kind:min_tier ("pickaxe:2") -> profile id
@export var tool_kind_profiles: Dictionary = {}
## lower-case ItemDef.Category name ("consumable") -> profile id
@export var category_profiles: Dictionary = {}
@export var default_profile: String = "generic"

@export_group("Render")
## Vertical FOV the hands are drawn with, whatever the gameplay FOV setting (BaseMaterial3D fov_override).
@export var fov: float = 72.0
## Depth squash toward the camera so the hands never clip into walls (BaseMaterial3D z_clip_scale).
@export_range(0.01, 1.0) var z_clip_scale: float = 0.12
## The flashlight starts beside the hands and would burn them white, so they get this soft light of
## their own while it is on: energy, reach (m) and position in camera space.
@export var torch_fill_energy: float = 0.35
@export var torch_fill_range: float = 1.6
@export var torch_fill_position: Vector3 = Vector3(0.05, 0.12, 0.1)

## Most the wrists bend (radians) to point the forearms along the profile's reach directions.
@export var max_wrist_bend: float = 1.1

@export_group("Clearance")
@export var lower_offset := Vector3(0.046, -0.067, 0.003)
@export var lower_speed := 9.0
@export var near_distance := 0.64
@export var pitch_start := 0.42
@export var pitch_full := 0.94

@export_group("Equip")
## Raise from below on slot switch: start offset (camera space) and pitch, and its duration.
@export var equip_time: float = 0.32
@export var equip_position: Vector3 = Vector3(0.02, -0.28, 0.06)
@export var equip_rotation: Vector3 = Vector3(-0.8, 0.0, 0.2)

@export_group("Sway")
## Idle breathing: position amplitude (m) and rate (Hz).
@export var idle_amplitude: float = 0.0035
@export var idle_rate: float = 0.35
## Look lag: radians of turn per pixel of mouse motion, its limit and how fast it springs back.
@export var look_sway_per_pixel: float = 0.0009
@export var look_sway_max: float = 0.09
@export var look_sway_return: float = 9.0
## Walk bob: side and vertical travel (m) and roll (rad) per stride at full walk.
@export var bob_side: float = 0.011
@export var bob_up: float = 0.012
@export var bob_roll: float = 0.025
## Sprint: hands lowered and turned aside, blended in at this rate.
@export var sprint_position: Vector3 = Vector3(0.02, -0.1, 0.05)
@export var sprint_rotation: Vector3 = Vector3(-0.35, 0.45, 0.15)
@export var jump_lag := 0.024
@export var landing_rebound := 0.028
@export var air_blend_speed := 11.0
@export var sprint_blend_speed: float = 7.0
## When a use restarts mid-motion, the old motion fades out over this long.
@export var use_crossfade: float = 0.08


static func load_default() -> ViewmodelConfig:
	var c := load(DEFAULT_PATH) as ViewmodelConfig
	return c if c != null else ViewmodelConfig.new()


func get_profile(profile_id: String) -> ViewmodelProfile:
	for p: ViewmodelProfile in profiles:
		if p.id == profile_id:
			return p
	return null


## The profile id an item uses (see the class description for the lookup order).
func resolve_id(def: ItemDef) -> String:
	if def == null:
		return default_profile
	if item_profiles.has(def.id):
		return str(item_profiles[def.id])
	if def.tool_kind != "":
		for tier in range(def.tool_tier, -1, -1):
			var key := "%s:%d" % [def.tool_kind, tier]
			if tool_kind_profiles.has(key):
				return str(tool_kind_profiles[key])
		if tool_kind_profiles.has(def.tool_kind):
			return str(tool_kind_profiles[def.tool_kind])
	var cat := str(ItemDef.Category.keys()[def.category]).to_lower()
	if category_profiles.has(cat):
		return str(category_profiles[cat])
	if def.is_consumable() and category_profiles.has("consumable"):
		return str(category_profiles["consumable"])
	return default_profile


func resolve(def: ItemDef) -> ViewmodelProfile:
	var p := get_profile(resolve_id(def))
	return p if p != null else get_profile(default_profile)
