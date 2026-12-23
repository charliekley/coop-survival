class_name DroneCharge
extends RefCounted
## The charge of a carried drone is part of its ITEM ID: "recon_drone#35" is a Petrel at 35 %, and the plain
## id is a full one. Slots, crates, pickups, saves and snapshots carry it without knowing (the reasoning of
## SeedGenes, which calls ensure() here at every point where ids enter). Steps of 5 %, so there are at most
## 20 derived definitions and malformed ids are ignored.

const ITEM := "recon_drone"
const MARK := "#"
const STEP := 5

static var _registered: Dictionary = {}


static func is_drone(item_id: String) -> bool:
	return item_id == ITEM or percent_of(item_id) >= 0 and item_id.begins_with(ITEM + MARK)


## The id without its charge (any other id comes back unchanged).
static func base_id(item_id: String) -> String:
	return ITEM if item_id.begins_with(ITEM + MARK) else item_id


## 0..100, or -1 for anything that is not a well-formed drone id.
static func percent_of(item_id: String) -> int:
	if item_id == ITEM:
		return 100
	if not item_id.begins_with(ITEM + MARK):
		return -1
	var code := item_id.substr(ITEM.length() + MARK.length())
	if code.length() > 2 or not code.is_valid_int():
		return -1
	var n := int(code)
	return n if n >= 0 and n < 100 and n % STEP == 0 and str(n) == code else -1


## The item id for a charge of 0..1, rounded down so that landing and relaunching never gains anything.
static func make_id(charge: float) -> String:
	var n := clampi(floori(clampf(charge, 0.0, 1.0) * 100.0 / STEP + 0.001) * STEP, 0, 100) if is_finite(charge) else 0
	return ITEM if n >= 100 else "%s%s%d" % [ITEM, MARK, n]


## Makes Content.get_item() work for a partly charged drone. Cheap no-op for every other id.
static func ensure(item_id: String) -> void:
	if not item_id.contains(MARK) or percent_of(item_id) < 0:
		return
	var items := _items()
	if items.is_empty() or items.has(item_id) or not items.has(ITEM):
		return
	var def := (items[ITEM] as ItemDef).duplicate() as ItemDef
	def.id = item_id
	def.display_name = "%s (%d%%)" % [def.display_name, percent_of(item_id)]
	items[item_id] = def
	_registered[item_id] = true


static func _items() -> Dictionary:
	var tree := Engine.get_main_loop() as SceneTree
	var content: Node = tree.root.get_node_or_null(^"Content") if tree != null else null
	return content.get("items") if content != null else {}


static func clear_cache() -> void:
	var items := _items()
	for id: String in _registered:
		items.erase(id)
	_registered.clear()
