class_name DirectivePanel
extends PanelContainer
## Top-left HUD line for the escape pod computer's current directive (world.story.directives):
## Short field lead and ingredient count. Detailed directions live in the PDA. Never
## modal, never takes input. Hidden when the chain is finished or the `show_hints` setting is off.
## Progress itself comes from server events (DirectiveService); this only displays it.

const WIDTH := 304.0
## Panel padding + accent edge around the wrapped text.
const TEXT_INSET := 24.0
const DONE_FLASH_S := 0.7
const BG := Color(0.03, 0.06, 0.08, 0.62)
const EDGE_WIDTH := 3
const HEADER := "MERIDIAN    /    %02d of %02d"
const HEADER_DONE := "RECORDED"
const HINT_PREFIX := "› "
const PROGRESS_SEPARATOR := "   "
const SETTING_KEY := "show_hints"

var _world: World
var _key: String = ""
var _title: Label
var _text: Label
var _progress: Label
var _style: StyleBoxFlat
var _shown_id: String = ""
var _flash_until: float = 0.0
var _bound: DirectiveService


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(WIDTH, 0)
	_style = StyleBoxFlat.new()
	_style.bg_color = BG
	_style.set_content_margin_all(9)
	_style.content_margin_left = 12
	_style.border_width_left = EDGE_WIDTH
	_style.border_color = UiStyle.COLOR_TEAL
	_style.set_corner_radius_all(3)
	add_theme_stylebox_override(&"panel", _style)
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override(&"separation", 3)
	add_child(v)
	_title = UiStyle.label("", UiStyle.VARIATION_SMALL)
	_title.add_theme_color_override(&"font_color", UiStyle.COLOR_TEAL)
	v.add_child(_title)
	_text = UiStyle.label("")
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size = Vector2(WIDTH - TEXT_INSET, 0)
	_text.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING
	v.add_child(_text)
	_progress = UiStyle.label("", UiStyle.VARIATION_SMALL)
	_progress.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_progress.add_theme_color_override(&"font_color", UiStyle.COLOR_AMBER)
	v.add_child(_progress)
	visible = false


## Narrows (or restores) the panel so it fits beside the compass on small windows (max WIDTH).
func set_panel_width(width: float) -> void:
	var w := minf(width, WIDTH)
	custom_minimum_size.x = w
	_text.custom_minimum_size.x = w - TEXT_INSET
	size.x = w


## Re-reads the directive state for `player_key`. Returns true while a directive is current (the HUD
## then hides the later objective card), whether or not hints are shown.
func refresh(world: World, player_key: String) -> bool:
	_bind(world, player_key)
	var svc := _service()
	if svc == null or not svc.has_record(player_key):
		visible = false
		return false
	var def := svc.get_current(player_key)
	var now := Time.get_ticks_msec() * 0.001
	var flashing := now < _flash_until
	var hints := bool(Settings.get_value(SETTING_KEY, true))
	visible = hints and (def != null or flashing)
	if flashing:
		_title.text = HEADER_DONE
		_title.add_theme_color_override(&"font_color", UiStyle.COLOR_GREEN)
		_style.border_color = UiStyle.COLOR_GREEN
	elif def != null:
		_title.text = HEADER % [svc.chain.find(def) + 1, svc.chain.size()]
		_title.add_theme_color_override(&"font_color", UiStyle.COLOR_TEAL)
		_style.border_color = UiStyle.COLOR_TEAL
	if def == null:
		return false
	if def.id != _shown_id:
		_shown_id = def.id
		_text.text = def.text
	_progress.text = progress_text(svc, player_key, def)
	_progress.visible = _progress.text != ""
	return true


## "SCRAP METAL 1/2   STONE 0/2" for obtain steps, "SCANS 1/2" for multi-scans, "" otherwise.
static func progress_text(svc: DirectiveService, player_key: String, def: DirectiveDef) -> String:
	if def.kind == DirectiveDef.KIND_CRAFT or def.kind == DirectiveDef.KIND_BUILD:
		var costs: Dictionary = Content.get_recipe(def.target).inputs if def.kind == DirectiveDef.KIND_CRAFT else Content.get_build_piece(def.target).cost
		var inv := svc.world.inventory.get_player_inventory(player_key)
		var parts := PackedStringArray()
		for id: String in costs:
			var have := inv.count_of(id) if inv != null else 0
			parts.append("%s %d/%d" % [Content.item_name(id).to_upper(), mini(have, costs[id]), costs[id]])
		return PROGRESS_SEPARATOR.join(parts)
	if def.kind == DirectiveDef.KIND_OBTAIN:
		var parts := PackedStringArray()
		for item: Variant in def.items:
			parts.append("%s %d/%d" % [Content.item_name(str(item)).to_upper(),
				svc.get_item_progress(player_key, def, str(item)), int(def.items[item])])
		return PROGRESS_SEPARATOR.join(parts)
	if def.goal() > 1:
		var p := svc.get_progress(player_key, def)
		return "SCANS %d/%d" % [p.x, p.y]
	return ""


## Send the player back to the printer as soon as the ingredients are in hand.
## Both the map and HUD use the same destination.
static func destination(world: World, step: DirectiveDef) -> String:
	if step.kind == DirectiveDef.KIND_CRAFT and step.poi == "crash_site":
		var recipe := Content.get_recipe(step.target)
		var inv := world.inventory.get_local_inventory()
		if recipe != null and inv != null and inv.has_items(recipe.inputs):
			return "pod"
	return step.poi


## Where the step's scan target stands (INF when it has none).
static func exact_spot(world: World, step: DirectiveDef) -> Vector3:
	if step.scan_key == "" or world.unlocks == null:
		return Vector3.INF
	return (world.unlocks.scannable_instances.get(step.scan_key, {}) as Dictionary).get("pos", Vector3.INF)


func get_text() -> String:
	return _text.text


func get_title() -> String:
	return _title.text


func get_progress_text() -> String:
	return _progress.text


func get_hint_text() -> String:
	return ""


func is_flashing() -> bool:
	return Time.get_ticks_msec() * 0.001 < _flash_until


func _bind(world: World, player_key: String) -> void:
	if world == _world and player_key == _key:
		return
	_world = world
	_key = player_key
	var svc := _service()
	if svc == _bound:
		return
	if _bound != null and is_instance_valid(_bound) and _bound.directive_completed.is_connected(_on_completed):
		_bound.directive_completed.disconnect(_on_completed)
	_bound = svc
	if svc != null:
		svc.directive_completed.connect(_on_completed)


func _service() -> DirectiveService:
	if _world == null or not is_instance_valid(_world) or _world.story == null:
		return null
	return _world.story.directives


func _on_completed(player_key: String, _directive_id: String) -> void:
	if player_key == _key:
		_flash_until = Time.get_ticks_msec() * 0.001 + DONE_FLASH_S
