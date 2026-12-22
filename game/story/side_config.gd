class_name SideConfig
extends Resource
## Tunables of the optional side stories (data/config/side_stories.tres).

const CONFIG_PATH := "res://data/config/side_stories.tres"

@export_group("The first passenger")
## Where the hide lies, from the lost pod (min, max m).
@export var hide_ring: Vector2 = Vector2(38, 72)
@export var hide_knocks: int = 2
## A pause this long ends a round of knocking.
@export var knock_pause_s: float = 1.3
@export var keepsake: String = "hush_mod"

@export_group("The trenches")
@export var trench_ring: Vector2 = Vector2(9, 34)
## How far along the cold rail the case stands, and how far it may be moved to find room.
@export var case_distance: float = 34.0
@export var case_shift: float = 16.0
## The clamps let go for this long when a beat passes.
@export var clamp_open_s: float = 6.0
@export var case_contents: Dictionary = {"titanium_ingot": 4, "glow_crystal": 6, "circuit_board": 2}

@export_group("Clues")
## Where the grazers' warm bed lies, from the middle of the grove (min, max m).
@export var bed_ring: Vector2 = Vector2(7, 30)

## How near (m) somebody must stand to use something.
@export var reach: float = 4.5


static func load_default() -> SideConfig:
	var cfg := load(CONFIG_PATH) as SideConfig
	return cfg if cfg != null else SideConfig.new()
