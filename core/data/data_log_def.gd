class_name DataLogDef
extends ContentDef
## A readable story log. Placed in the world via a `DataLogPickup`, or granted by scans.
## Story content is pure data: add a .tres in data/logs/, place it, done.

@export var author: String = ""
## In-world timestamp string, free-form ("Day 0, 03:12 ship time").
@export var timestamp: String = ""
@export_multiline var body: String = ""
## Story arc/chapter id for grouping in the log reader ("crash", "signal", ...).
@export var arc: String = "crash"
## Order within the arc.
@export var order: int = 0
## Where a pickup for this log is placed in the world: a GameEnvironment POI name
## ("crash_site", "pod", "cave", "artifact"...). "" = not placed (granted by scans etc).
@export var spawn_poi: String = ""
## Offset from the POI in meters (y is ignored: pickups sit on the terrain).
@export var spawn_offset: Vector3 = Vector3.ZERO
## Open the log reader as soon as the local player receives it (story beats such as the finale).
@export var auto_open: bool = false
