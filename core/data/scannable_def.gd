class_name ScannableDef
extends ContentDef
## Something the scanner can analyze. Place a `Scannable` node in a scene with `scannable_id` = this id.

## Blueprints unlocked for the scanning player when the scan completes.
@export var unlocks_blueprints: PackedStringArray = []
## How many distinct instances must be scanned (fragments). 1 = single scan.
@export var scans_required: int = 1
@export var scan_time: float = 3.0
## Optional data log granted on completion.
@export var grants_log: String = ""
## Optional readouts that change with every distinct instance scanned: the Nth instance a player scans
## grants log_sequence[N-1] (later instances repeat nothing new). Used by Tender relics.
@export var log_sequence: PackedStringArray = []


func validate(db: Object) -> PackedStringArray:
	var errs := super.validate(db)
	for b: String in unlocks_blueprints:
		if not db.call("has_blueprint", b):
			errs.append("scannable %s unlocks unknown blueprint '%s'" % [id, b])
	if grants_log != "" and not db.call("has_log", grants_log):
		errs.append("scannable %s grants unknown log '%s'" % [id, grants_log])
	for l: String in log_sequence:
		if not db.call("has_log", l):
			errs.append("scannable %s log_sequence has unknown log '%s'" % [id, l])
	return errs
