class_name CraftingPanel
extends VBoxContainer
## Recipe list for one station ("hand" or a machine station). Shows available recipes with
## have/need inputs and a Craft button, and locked recipes greyed out with their blueprint hint.

signal toast(text: String)

const LIST_MIN_HEIGHT := 300.0

## Shift-click on Craft queues up to this many.
const BULK_COUNT := 5

var station: String = "hand"
var station_entity_id: int = 0

var _world: World
var _list: VBoxContainer
var _dirty: bool = false
var _title: Label


func setup(world: World, p_station: String = "hand", entity_id: int = 0) -> void:
	_world = world
	station = p_station
	station_entity_id = entity_id
	if _list == null:
		_build()
	_connect_signals()
	refresh()


func set_station(p_station: String, entity_id: int) -> void:
	station = p_station
	station_entity_id = entity_id
	refresh()


func _build() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_title = UiStyle.label("Crafting", UiStyle.VARIATION_HEADER)
	add_child(_title)
	var scroll := UiScreen.make_scroll(LIST_MIN_HEIGHT)
	add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)


func _connect_signals() -> void:
	if _world == null:
		return
	_try_connect(_world.inventory, &"inventory_changed")
	_try_connect(_world.unlocks, &"unlocks_changed")
	_try_connect(_world.crafting, &"craft_finished")
	_try_connect(_world.crafting, &"craft_failed")


func _try_connect(obj: Object, sig: StringName) -> void:
	if obj != null and obj.has_signal(sig) and not obj.is_connected(sig, _on_changed):
		obj.connect(sig, _on_changed)


# Signals have varying arities; a vararg-free handler per arity keeps this simple.
func _on_changed(_a: Variant = null, _b: Variant = null, _c: Variant = null) -> void:
	if not _dirty:
		_dirty = true
		_flush.call_deferred()


func _flush() -> void:
	_dirty = false
	if is_inside_tree():
		refresh()


func refresh() -> void:
	if _list == null:
		return
	UiStyle.clear_children(_list)
	_title.text = "Crafting" if station == "hand" else "%s" % station.capitalize()
	if _world == null or _world.crafting == null:
		return
	var key := _world.local_player_key()
	var available: Dictionary = {}
	for r: RecipeDef in _world.crafting.get_available_recipes(key, station):
		available[r.id] = true
	var recipes := Content.recipes_for_station(station)
	recipes.sort_custom(func(a: RecipeDef, b: RecipeDef) -> bool:
		var aa: bool = available.has(a.id)
		var bb: bool = available.has(b.id)
		return (aa and not bb) or (aa == bb and a.id < b.id))
	if recipes.is_empty():
		_list.add_child(UiStyle.label("No recipes for this station.", UiStyle.VARIATION_DIM))
	var inv := _world.inventory.get_local_inventory() if _world.inventory != null else null
	for r: RecipeDef in recipes:
		_list.add_child(_make_row(r, available.has(r.id), inv))


func _make_row(r: RecipeDef, unlocked: bool, inv: Inventory) -> Control:
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"InnerPanel"
	if not unlocked:
		panel.modulate = Color(1, 1, 1, 0.55)
	var row := HBoxContainer.new()
	panel.add_child(row)
	var out_id := "" if r.outputs.is_empty() else str(r.outputs.keys()[0])
	var icon := ItemIconView.new()
	icon.custom_minimum_size = Vector2(44, 44)
	icon.set_item(out_id)
	row.add_child(icon)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	var name_text := r.display_name if r.display_name != "" else UiStyle.format_items(r.outputs)
	info.add_child(UiStyle.label("%s   (%s, %.1fs)" % [name_text, UiStyle.format_items(r.outputs), r.craft_time]))
	var all_have := true
	var inputs := HBoxContainer.new()
	info.add_child(inputs)
	for k: Variant in r.inputs:
		var need := int(r.inputs[k])
		var have := inv.count_of(str(k)) if inv != null else 0
		if have < need:
			all_have = false
		inputs.add_child(UiStyle.label("%s %d/%d" % [UiStyle.item_name(str(k)), have, need], UiStyle.VARIATION_GOOD if have >= need else UiStyle.VARIATION_BAD))
	if not unlocked:
		var bp := Content.get_blueprint(r.requires_blueprint) if r.requires_blueprint != "" else null
		var hint := bp.hint if bp != null and bp.hint != "" else "Locked"
		info.add_child(UiStyle.label("Locked: " + hint, UiStyle.VARIATION_WARN))
	var btn := UiStyle.button("Craft", &"AccentButton")
	btn.disabled = not unlocked or not all_have
	btn.pressed.connect(func() -> void: _craft(r.id, BULK_COUNT if Input.is_key_pressed(KEY_SHIFT) else 1))
	btn.tooltip_text = "Shift-click: craft up to %d" % BULK_COUNT
	btn.focus_mode = Control.FOCUS_NONE
	row.add_child(btn)
	return panel


func _craft(recipe_id: String, wanted: int = 1) -> void:
	if _world == null or _world.crafting == null:
		return
	var n := affordable_count(recipe_id, wanted)
	if n > 0:
		_world.crafting.request_craft(recipe_id, station_entity_id, n)


## How many of `recipe_id` (up to `wanted`) the local player can queue now: inputs in the backpack
## and free queue slots. At least 1 so a single click still reports why it failed.
func affordable_count(recipe_id: String, wanted: int) -> int:
	var r := Content.get_recipe(recipe_id)
	var inv := _world.inventory.get_local_inventory() if _world.inventory != null else null
	if r == null or inv == null or wanted <= 1:
		return 1
	var n := wanted
	for k: Variant in r.inputs:
		var need := int(r.inputs[k])
		if need > 0:
			n = mini(n, inv.count_of(str(k)) / need)
	var key := _world.local_player_key()
	n = mini(n, _world.crafting.config.max_queue - _world.crafting.get_queue(key).size())
	return maxi(n, 1)
