class_name ResearchScreen
extends UiScreen
## Research (J): every blueprint by tier. Unlocked ones show what they unlock, locked ones show the
## hint and scan progress of the scannables that grant them.

const TIER_NAMES: Dictionary = {1: "Tier 1 - Survival", 2: "Tier 2 - Industry", 3: "Tier 3 - Advanced"}

var _list: VBoxContainer


func _init() -> void:
	screen_id = "research"
	title = "Research"
	super._init()


func _build_body(body: VBoxContainer) -> void:
	var scroll := make_scroll(420)
	body.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)


func _on_open(_p_data: Dictionary) -> void:
	refresh()


func refresh() -> void:
	UiStyle.clear_children(_list)
	var by_tier: Dictionary = {}
	for id: String in Content.blueprints:
		var bp: BlueprintDef = Content.blueprints[id]
		if not by_tier.has(bp.tier):
			by_tier[bp.tier] = []
		(by_tier[bp.tier] as Array).append(bp)
	var tiers: Array = by_tier.keys()
	tiers.sort()
	for tier: int in tiers:
		_list.add_child(UiStyle.label(str(TIER_NAMES.get(tier, "Tier %d" % tier)), UiStyle.VARIATION_HEADER))
		var bps: Array = by_tier[tier]
		bps.sort_custom(func(a: BlueprintDef, b: BlueprintDef) -> bool: return a.id < b.id)
		for bp: BlueprintDef in bps:
			_list.add_child(_make_row(bp))
	if tiers.is_empty():
		_list.add_child(UiStyle.label("No blueprints known.", UiStyle.VARIATION_DIM))


## {"unlocked": bool, "scans": [{"name", "have", "need"}]} for a blueprint and player key.
func get_status(bp: BlueprintDef) -> Dictionary:
	var key := get_local_key()
	var unlocked := bp.default_unlocked
	if world != null and world.unlocks != null:
		unlocked = world.unlocks.is_blueprint_unlocked(key, bp.id)
		if world.unlocks.has_method("get_blueprint_status"):
			var st: Variant = world.unlocks.call("get_blueprint_status", key, bp.id)
			if st is Dictionary and (st as Dictionary).has("unlocked"):
				unlocked = bool((st as Dictionary)["unlocked"])
	var scans: Array[Dictionary] = []
	for sid: String in Content.scannables:
		var sc: ScannableDef = Content.scannables[sid]
		if sc.unlocks_blueprints.has(bp.id):
			var have := world.unlocks.get_scan_count(key, sid) if world != null and world.unlocks != null else 0
			scans.append({"name": sc.display_name if sc.display_name != "" else sid, "have": have, "need": sc.scans_required})
	return {"unlocked": unlocked, "scans": scans}


func _unlock_names(bp: BlueprintDef) -> PackedStringArray:
	var out := PackedStringArray()
	for r: String in bp.unlocks_recipes:
		var rd := Content.get_recipe(r)
		out.append(rd.display_name if rd != null and rd.display_name != "" else r)
	for p: String in bp.unlocks_build_pieces:
		var pd := Content.get_build_piece(p)
		out.append((pd.display_name if pd != null and pd.display_name != "" else p) + " (build)")
	return out


func _make_row(bp: BlueprintDef) -> Control:
	var st := get_status(bp)
	var unlocked: bool = st["unlocked"]
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"InnerPanel"
	if not unlocked:
		panel.modulate = Color(1, 1, 1, 0.7)
	var v := VBoxContainer.new()
	panel.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	head.add_child(UiStyle.label("[OK]" if unlocked else "[ ]", UiStyle.VARIATION_GOOD if unlocked else UiStyle.VARIATION_DIM))
	head.add_child(UiStyle.label(bp.display_name if bp.display_name != "" else bp.id))
	if bp.description != "":
		var d := UiStyle.label(bp.description, UiStyle.VARIATION_DIM)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(d)
	var names := _unlock_names(bp)
	if not names.is_empty():
		v.add_child(UiStyle.label("Unlocks: " + ", ".join(names), UiStyle.VARIATION_SMALL))
	if not unlocked:
		if bp.hint != "":
			v.add_child(UiStyle.label("Hint: " + bp.hint, UiStyle.VARIATION_WARN))
		for s: Dictionary in st["scans"]:
			v.add_child(UiStyle.label("Scan %s: %d/%d" % [s["name"], s["have"], s["need"]], UiStyle.VARIATION_SMALL))
	return panel
