class_name ChangesConfig
extends Resource
## Tunables of how the world answers to discoveries (data/config/changes.tres).

const CONFIG_PATH := "res://data/config/changes.tres"

@export_group("Glowing pool")
## Where the resident family nests, from the middle of the pool (min, max m).
@export var nest_ring: Vector2 = Vector2(17, 46)
@export var nest_size: int = 3
## Someone must be this near for the family to be about, and at least this far when it appears (m).
@export var nest_wake: float = 110.0
@export var nest_hide: float = 26.0

@export_group("Stone ring")
@export var posts: int = 6
@export var post_radius: float = 10.6
## The platform's air: radius from the middle (m) and headroom.
@export var air_radius: float = 9.0
@export var air_height: float = 6.0
## Largest swing of a balance beam (degrees), and how much of it is left between beats.
@export var beam_swing: float = 11.0
@export var beam_rest: float = 0.25

@export_group("Memory of the herds")
## Creatures whose deaths the herds remember.
@export var herd: PackedStringArray = PackedStringArray(["lantern_grazer", "drifter"])
## Kills by people that make every herd wary, and the most they remember.
@export var wary_at: float = 5.0
@export var memory_max: float = 10.0
## Share of the memory left after each dawn.
@export var fade: float = 0.6
## Factor on how close people get before a wary grazer runs.
@export var wary_flee: float = 1.8


static func load_default() -> ChangesConfig:
	var cfg := load(CONFIG_PATH) as ChangesConfig
	return cfg if cfg != null else ChangesConfig.new()
