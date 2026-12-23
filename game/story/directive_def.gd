class_name DirectiveDef
extends ContentDef
## One step of the escape pod's "first 15 minutes" directive chain (data: `data/directives/<id>.tres`).
## The pod computer speaks, never the player: `text` is a terse system line for the HUD, `description`
## the longer PDA entry. Completion comes from a server event of `kind` (see DirectiveService).

const KIND_LEAVE_AIR := "leave_air"
const KIND_BLUEPRINT := "blueprint"
const KIND_SCAN := "scan"
const KIND_OBTAIN := "obtain"
const KIND_CRAFT := "craft"
const KIND_CONSUME := "consume"
const KIND_BUILD := "build"
const KIND_LOG := "log"
const KINDS: PackedStringArray = [KIND_LEAVE_AIR, KIND_BLUEPRINT, KIND_SCAN, KIND_OBTAIN, KIND_CRAFT, KIND_CONSUME, KIND_BUILD, KIND_LOG]

## Position in the chain (ascending; gaps are fine so steps can be inserted).
@export var order: int = 0
## leave_air: be outside breathable air · blueprint: `target` unlocked · scan: `count` scans of scannable
## `target` · obtain: gather/receive `items` · craft: recipe `target` crafted (or its output carried) ·
## consume: eat/drink item `target` ("" = any) that raises `stat` ("" = any) · log: log `target` collected.
@export_enum("leave_air", "blueprint", "scan", "obtain", "craft", "consume", "build", "log") var kind: String = KIND_OBTAIN
@export var target: String = ""
@export var count: int = 1
## obtain: item id -> count. Items gathered or received while the step is active count, as do items carried.
@export var items: Dictionary = {}
## consume: the consume effect that must be positive ("thirst", "hunger"...).
@export var stat: String = ""
## The HUD line, in the pod computer's voice (upper case, terse, no "I"/"you" from the player).
@export_multiline var text: String = ""
## Short control hint under the line ("HOLD [LMB] WITH THE SCANNER").
@export var hint: String = ""
## Optional GameEnvironment POI the compass points at while this step is current.
@export var poi: String = ""
@export var poi_label: String = ""
## Scan prop (ScanProps.LAYOUT key) the compass points at instead of the middle of `poi`; "" = none.
@export var scan_key: String = ""
## Done for everyone once any player completes it (co-op: a teammate's work counts).
@export var shared: bool = false


## Total units the progress readout counts to (obtain: sum of item counts, scan: count, else 1).
func goal() -> int:
	match kind:
		KIND_OBTAIN:
			var n := 0
			for item: Variant in items:
				n += int(items[item])
			return maxi(n, 1)
		KIND_SCAN:
			return maxi(count, 1)
	return 1


func validate(db: Object) -> PackedStringArray:
	var errs := super.validate(db)
	if not KINDS.has(kind):
		errs.append("directive %s has unknown kind '%s'" % [id, kind])
	if text.strip_edges() == "":
		errs.append("directive %s has no text" % id)
	match kind:
		KIND_BLUEPRINT:
			if not db.call("has_blueprint", target):
				errs.append("directive %s: unknown blueprint '%s'" % [id, target])
		KIND_SCAN:
			if db.call("get_scannable", target) == null:
				errs.append("directive %s: unknown scannable '%s'" % [id, target])
		KIND_OBTAIN:
			if items.is_empty():
				errs.append("directive %s: obtain needs items" % id)
			for item: Variant in items:
				if not db.call("has_item", str(item)) or int(items[item]) <= 0:
					errs.append("directive %s: bad item '%s'" % [id, item])
		KIND_CRAFT:
			if not db.call("has_recipe", target):
				errs.append("directive %s: unknown recipe '%s'" % [id, target])
		KIND_CONSUME:
			if target != "" and not db.call("has_item", target):
				errs.append("directive %s: unknown item '%s'" % [id, target])
		KIND_BUILD:
			if not db.call("has_build_piece", target):
				errs.append("directive %s: unknown build piece '%s'" % [id, target])
		KIND_LOG:
			if not db.call("has_log", target):
				errs.append("directive %s: unknown log '%s'" % [id, target])
	return errs
