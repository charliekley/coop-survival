class_name BlueprintDef
extends ContentDef
## An unlockable piece of knowledge. Unlocking it makes recipes/build pieces available.

@export var unlocks_recipes: PackedStringArray = []
@export var unlocks_build_pieces: PackedStringArray = []
## Unlocked for every player from the start.
@export var default_unlocked: bool = false
## Shown in the research UI while locked, e.g. "Scan the crashed fabricator".
@export var hint: String = ""
## Tier for UI grouping/progression (1 = early game).
@export var tier: int = 1


func validate(db: Object) -> PackedStringArray:
	var errs := super.validate(db)
	for r: String in unlocks_recipes:
		if not db.call("has_recipe", r):
			errs.append("blueprint %s unlocks unknown recipe '%s'" % [id, r])
	for p: String in unlocks_build_pieces:
		if not db.call("has_build_piece", p):
			errs.append("blueprint %s unlocks unknown build piece '%s'" % [id, p])
	return errs
