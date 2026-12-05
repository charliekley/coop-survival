class_name UiStyle
extends RefCounted
## Shared look-and-feel constants and tiny widget helpers. The Theme resource
## (`ui/theme/landfall_theme.tres`) holds the styleboxes; this holds the colours and sizes that
## code-built widgets need.

const THEME_PATH := "res://ui/theme/landfall_theme.tres"

const COLOR_TEAL := Color(0.25, 0.85, 0.78)
const COLOR_AMBER := Color(1.0, 0.72, 0.2)
const COLOR_RED := Color(0.95, 0.35, 0.3)
const COLOR_GREEN := Color(0.45, 0.92, 0.6)
const COLOR_DIM := Color(0.58, 0.68, 0.72)
const COLOR_TEXT := Color(0.88, 0.94, 0.96)
const COLOR_HEALTH := Color(0.92, 0.32, 0.36)
const COLOR_OXYGEN := Color(0.35, 0.75, 1.0)
const COLOR_HUNGER := Color(0.95, 0.65, 0.25)
const COLOR_THIRST := Color(0.35, 0.55, 0.95)
const COLOR_STAMINA := Color(0.85, 0.9, 0.45)

const SLOT_SIZE := Vector2(60, 60)
const SPACING := 8
const SCREEN_MIN_SIZE := Vector2(980, 560)

const VARIATION_HEADER := &"HeaderLabel"
const VARIATION_TITLE := &"TitleLabel"
const VARIATION_DIM := &"DimLabel"
const VARIATION_WARN := &"WarnLabel"
const VARIATION_BAD := &"BadLabel"
const VARIATION_GOOD := &"GoodLabel"
const VARIATION_SMALL := &"SmallLabel"

## Sound every UiStyle.button plays when pressed.
const CLICK_SOUND := "ui_click"
static var _theme: Theme


## Releases the cached theme (App calls this at exit).
static func clear_cache() -> void:
	_theme = null


static func get_theme() -> Theme:
	if _theme == null:
		_theme = load(THEME_PATH) as Theme
	return _theme


static func label(text: String, variation: StringName = &"") -> Label:
	var l := Label.new()
	l.text = text
	if variation != &"":
		l.theme_type_variation = variation
	return l


static func button(text: String, variation: StringName = &"") -> Button:
	var b := Button.new()
	b.text = text
	if variation != &"":
		b.theme_type_variation = variation
	b.pressed.connect(func() -> void: _click(b))
	return b


## UI click sound. Played from the window, not the button, so it survives the button closing its screen.
static func _click(b: Button) -> void:
	if b.is_inside_tree():
		Sfx.play_ui(b.get_window(), CLICK_SOUND)


static func spacer(expand: bool = true) -> Control:
	var c := Control.new()
	if expand:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c


static func clear_children(node: Node) -> void:
	for c: Node in node.get_children():
		node.remove_child(c)
		c.queue_free()


## "Copper Ingot" style display name for any content id; falls back to the id.
static func item_name(item_id: String) -> String:
	return Content.item_name(item_id)


## "3x Copper Ingot, 1x Resin" for an {item_id: count} dictionary.
static func format_items(items: Dictionary) -> String:
	var parts: PackedStringArray = []
	for k: Variant in items:
		parts.append("%dx %s" % [int(items[k]), item_name(str(k))])
	return ", ".join(parts)
