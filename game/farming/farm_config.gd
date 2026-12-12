class_name FarmConfig
extends Resource
## Tunables for the water collector and growbeds (data/config/farming.tres).

const CONFIG_PATH := "res://data/config/farming.tres"

# --- Water collector -------------------------------------------------------------------------
## Water units per second a collector gathers in the meadow by day (x MachineDef.params.rate_mult).
@export var collector_base_rate: float = 0.05
## Multiplier per biome id; badlands and barrens are dry.
@export var collector_biome_mult: Dictionary = {"meadow": 1.0, "grove": 1.6, "badlands": 0.5, "barrens": 0.35}
## Multiplier at night (dew).
@export var collector_night_mult: float = 2.0
## Thirst restored per water unit when drinking straight from the collector.
@export var thirst_per_unit: float = 1.0
## Water units drunk per drink action.
@export var drink_units: float = 25.0
## Below this thirst the prompt offers "Drink"; at or above it offers to bottle water.
@export var drink_below_thirst: float = 90.0
## Max distance (m) from the machine for interaction requests.
@export var interact_reach: float = 4.5

# --- Growbeds --------------------------------------------------------------------------------
## Water units each growing plant uses per second.
@export var water_use_per_s: float = 0.02
## Water units one item adds to a bed.
@export var bed_water_items: Dictionary = {"water_pouch": 40.0, "filtered_water": 40.0, "water_bulb": 20.0}
## Item that speeds growth, how long one dose lasts (s) and the growth multiplier while it does.
@export var fertilizer_item: String = "fertilizer"
@export var fertilizer_seconds: float = 600.0
@export var fertilizer_mult: float = 2.0
## Sun strength (0..1) needed outdoors to grow.
@export var min_sun: float = 0.2
## Seconds between sky-exposure / grow-light checks.
@export var light_check_interval: float = 1.0
## Height (m) of the upward ray that tests for a roof.
@export var sky_ray_height: float = 40.0
## Stages shown: 0 seed mound .. last = ripe. Growth fraction at which each stage starts.
@export var stage_starts: PackedFloat32Array = PackedFloat32Array([0.0, 0.25, 0.6, 1.0])
## Visual scale of the reused flora model per stage.
@export var stage_scales: PackedFloat32Array = PackedFloat32Array([0.0, 0.2, 0.4, 0.6])
@export var crops: Array[CropDef] = []


func get_crop(seed_item: String) -> CropDef:
	for c: CropDef in crops:
		if c.seed_item == seed_item:
			return c
	return null


func stage_for(growth: float) -> int:
	var stage := 0
	for i in stage_starts.size():
		if growth >= stage_starts[i]:
			stage = i
	return stage


func ripe_stage() -> int:
	return stage_starts.size() - 1
