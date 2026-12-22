class_name ItemDef
extends ContentDef
## An item that can sit in an inventory slot.

enum Category { RESOURCE, REFINED, TOOL, CONSUMABLE, EQUIPMENT, DEPLOYABLE, STORY }

@export var category: Category = Category.RESOURCE
@export_range(1, 999) var max_stack: int = 50
## Tool behaviour when used with the primary action: "" (none), "pickaxe", "axe", "knife",
## "scanner", "weapon", "build_tool".
@export var tool_kind: String = ""
## Gather tier for pickaxe/axe; resource nodes require tool_tier >= node.required_tier.
@export var tool_tier: int = 0
## Damage when hitting creatures with this item (0 = can't attack meaningfully).
@export var damage: float = 0.0
## Seconds between repeated primary uses while the button is held.
@export var use_interval: float = 0.5
## Equipment slot this item goes in ("" = not equippable). See docs/ARCHITECTURE.md.
@export var equip_slot: String = ""
## Free-form numeric stats, e.g. {"o2_capacity": 60.0} for tanks.
@export var stats: Dictionary = {}
## Side-grades: the ordinary item this one trades against ("" = none). The item card compares the two.
@export var variant_of: String = ""
## Build piece this carried item turns into: using it starts placement ("" = none, see BuildPieceDef.deploy_item).
@export var deploys: String = ""
## Consumable effects applied on use, e.g. {"hunger": 30.0, "thirst": 10.0, "health": 0.0, "oxygen": 0.0}
@export var consume_effects: Dictionary = {}
## One line on how to use it, shown in the PDA and above the hotbar ("Hold left click on rock ...").
@export var usage: String = ""
## Placeholder visuals: tint used for generated icons/meshes until real art exists.
@export var color: Color = Color(0.8, 0.8, 0.8)


func validate(db: Object) -> PackedStringArray:
	var errs := super.validate(db)
	if variant_of != "" and (variant_of == id or not db.call("has_item", variant_of)):
		errs.append("item %s is a variant of unknown item '%s'" % [id, variant_of])
	if deploys != "" and not db.call("has_build_piece", deploys):
		errs.append("item %s deploys unknown piece '%s'" % [id, deploys])
	return errs


func is_consumable() -> bool:
	return not consume_effects.is_empty()


func get_stat(stat_name: String, default_value: float = 0.0) -> float:
	return float(stats.get(stat_name, default_value))
