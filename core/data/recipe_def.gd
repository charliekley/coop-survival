class_name RecipeDef
extends ContentDef
## A crafting/processing recipe. Inputs and outputs are {item_id: count}.

@export var inputs: Dictionary = {}
@export var outputs: Dictionary = {}
## Where it can be made: "hand" (personal crafting), "fabricator", "smelter", ...
## Machines match recipes by station id (MachineDef.station).
@export var station: String = "hand"
@export var craft_time: float = 1.0
## Blueprint that must be unlocked for the crafting player. "" = always available.
@export var requires_blueprint: String = ""


func validate(db: Object) -> PackedStringArray:
	var errs := super.validate(db)
	for k: Variant in inputs.keys() + outputs.keys():
		if not db.call("has_item", str(k)):
			errs.append("recipe %s references unknown item '%s'" % [id, k])
	if outputs.is_empty():
		errs.append("recipe %s has no outputs" % id)
	if requires_blueprint != "" and not db.call("has_blueprint", requires_blueprint):
		errs.append("recipe %s requires unknown blueprint '%s'" % [id, requires_blueprint])
	return errs
