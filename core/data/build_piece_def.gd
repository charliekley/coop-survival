class_name BuildPieceDef
extends ContentDef
## A placeable building piece or machine.

enum Snap { NONE, GRID_FLOOR, GRID_WALL, FREE }

## Scene instanced for the piece (res:// path to .tscn). Root should be a Node3D.
@export_file("*.tscn") var scene_path: String = ""
@export var cost: Dictionary = {}
@export var snap: Snap = Snap.GRID_FLOOR
## Requires blueprint ("" = always available).
@export var requires_blueprint: String = ""
## Fraction of cost refunded on deconstruction.
@export_range(0.0, 1.0) var refund_ratio: float = 1.0
## If this piece is a machine, the MachineDef id ("" = plain structure).
@export var machine_id: String = ""
## Build menu group: "structure" (walls, floors...), "utility" (crates, tethers, lamps...), "power", "machine".
@export var build_category: String = "structure"
@export var max_health: float = 200.0
## False for fixtures the game places itself (the escape pod's locker, workbench and bunk): not in the
## build menu, never placed by players, can't be deconstructed.
@export var buildable: bool = true
## For pieces placed out of the hand (`buildable` false): the carried item that becomes this piece. It is the
## whole cost and needs neither builder tool nor blueprint.
@export var deploy_item: String = ""


func validate(db: Object) -> PackedStringArray:
	var errs := super.validate(db)
	if scene_path != "" and not ResourceLoader.exists(scene_path):
		errs.append("build piece %s scene missing: %s" % [id, scene_path])
	for k: Variant in cost:
		if not db.call("has_item", str(k)):
			errs.append("build piece %s costs unknown item '%s'" % [id, k])
	if machine_id != "" and not db.call("has_machine", machine_id):
		errs.append("build piece %s references unknown machine '%s'" % [id, machine_id])
	return errs
