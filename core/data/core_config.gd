class_name CoreConfig
extends Resource
## Engine-level tunables owned by the lead. Gameplay systems keep their own config resources.

@export var default_port: int = 24565
@export var max_players: int = 4
@export var autosave_interval_s: float = 180.0
@export var save_backups: int = 3
## Seconds a client waits for the host before giving up.
@export var connect_timeout_s: float = 10.0
