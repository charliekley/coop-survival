class_name CraftingConfig
extends Resource
## Tunables for crafting, scanning and story pickups. Loaded from data/config/crafting.tres.

const PATH := "res://data/config/crafting.tres"

## Intact fabricators finish basic work faster. Specialist recipes keep their own duration.
@export var basic_time_scale: float = 0.75
## Max queued crafts per player (including the one in progress).
@export var max_queue: int = 5
## Max distance (m) between a player and the station entity they craft at.
@export var station_reach: float = 5.0
## Max distance (m) between a player and a scannable instance when a scan is accepted.
@export var scan_reach: float = 6.0
## Timed scans (landmarks): the server accepts the scan only after this fraction of
## ScannableDef.scan_time has passed since the scanner reported the scan's start (allows for jitter).
@export_range(0.1, 1.0, 0.05) var scan_time_tolerance: float = 0.75
## Max distance (m) between a player and a log pickup when it is collected.
@export var log_reach: float = 4.0
## Station crafts may also use materials from storage crates within this distance (m) of the station.
@export var station_storage_radius: float = 8.0
## Build pieces whose container a station draws from (storage crates, the escape pod locker).
@export var storage_piece_ids: PackedStringArray = PackedStringArray(["storage_crate", "pod_locker", "crawler"])
## Max count of one "craft N" request.
@export var max_batch: int = 10
## Pause progress briefly when aim leaves a target while the button stays held.
@export var scan_grace_seconds: float = 0.22
## How long (s) the scanner waits for the server's answer before it may re-send a scan.
@export var scan_pending_timeout: float = 2.0


static func load_default() -> CraftingConfig:
	var cfg := load(PATH) as CraftingConfig
	return cfg if cfg != null else CraftingConfig.new()
