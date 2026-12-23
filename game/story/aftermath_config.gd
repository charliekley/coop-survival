class_name AftermathConfig
extends Resource
## Tunables of what each ending leaves in the world (data/config/aftermath.tres).

const CONFIG_PATH := "res://data/config/aftermath.tres"

@export_group("Places")
## Distance from the point of interest a site is looked for (min, max m).
@export var landing_ring: Vector2 = Vector2(24, 70)
@export var overflow_ring: Vector2 = Vector2(17, 60)
@export var station_ring: Vector2 = Vector2(27, 75)
## Feet to target (m).
@export var reach: float = 5.0

@export_group("Workshop (crew lifted)")
## Raw item -> [finished item, how many one raw item makes].
@export var workshop: Dictionary = {}
## Raw items the bin holds.
@export var intake_cap: int = 60
@export var bowls: int = 6
## Bowls eaten in a night with work, and how much more gets done then.
@export var bowls_per_night: int = 2
@export var fed_bonus: float = 1.25
## A food item must restore this much hunger to count as a bowl.
@export var bowl_min_hunger: float = 12.0

@export_group("Eggs (crew lifted)")
## Items that water the tray and the number of days it must be watered.
@export var egg_water: PackedStringArray = PackedStringArray()
@export var egg_days: int = 4

@export_group("Parcels (nursery kept)")
@export var first_parcel: Dictionary = {}
@export var parcels: Array[Dictionary] = []
## Mornings that may pile up in the basket.
@export var parcels_waiting: int = 3
## Things the crew hang on the hook as a wish: [item, count, what comes back].
@export var wishes: Array[Array] = []

@export_group("Second car (both)")
@export var car_parcel: Dictionary = {}
## Seconds the counterweight takes to fill again (one beat of the pumps).
@export var refill_s: float = 41.0
@export var ride_fade_s: float = 0.6

@export_group("Wildlife")
## Grazers alive at once after the nursery flooded, as a share, until the tray hatches.
@export var flooded_grazers: float = 0.5
@export var kept_grazers: int = 3
@export var crossing_grazers: int = 1
## How close people get before grazers run, once the crew below looks after the nursery.
@export var kept_flee: float = 0.55
@export var kept_stalkers: int = 1


static func load_default() -> AftermathConfig:
	var cfg := load(CONFIG_PATH) as AftermathConfig
	return cfg if cfg != null else AftermathConfig.new()
