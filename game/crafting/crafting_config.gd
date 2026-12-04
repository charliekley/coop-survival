class_name CraftingConfig
extends Resource
## Tunables for crafting, scanning and story pickups. Loaded from data/config/crafting.tres.

const PATH := "res://data/config/crafting.tres"

## Max queued crafts per player (including the one in progress).
@export var max_queue: int = 5
## Max distance (m) between a player and the station entity they craft at.
@export var station_reach: float = 5.0
## Max distance (m) between a player and a scannable instance when a scan is accepted.
@export var scan_reach: float = 6.0
## Max distance (m) between a player and a log pickup when it is collected.
@export var log_reach: float = 4.0
## Max count of one "craft N" request.
@export var max_batch: int = 10
## How long (s) the scanner waits for the server's answer before it may re-send a scan.
@export var scan_pending_timeout: float = 2.0


static func load_default() -> CraftingConfig:
	var cfg := load(PATH) as CraftingConfig
	return cfg if cfg != null else CraftingConfig.new()
