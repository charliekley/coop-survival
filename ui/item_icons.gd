class_name ItemIcons
extends RefCounted
## Item icons. Uses `ItemDef.icon_path` when set, otherwise generates a stylized rounded-square
## icon tinted by `ItemDef.color` (the initials are drawn by `ItemIconView` as a Label on top).

const ICON_SIZE := 64
const CORNER_RADIUS := 14.0
const BORDER_WIDTH := 3.0
const FALLBACK_COLOR := Color(0.6, 0.65, 0.7)
const BORDER_LIGHTEN := 0.35
const TOP_LIGHTEN := 0.18
const BOTTOM_DARKEN := 0.35

static var _cache: Dictionary = {}


## Texture for an item id (cached). Unknown ids get a neutral grey icon.
static func get_icon(item_id: String) -> Texture2D:
	if _cache.has(item_id):
		return _cache[item_id]
	var def: ItemDef = Content.get_item(item_id) if Content.has_item(item_id) else null
	var tex: Texture2D = null
	if def != null and def.icon_path != "" and ResourceLoader.exists(def.icon_path):
		tex = load(def.icon_path) as Texture2D
	if tex == null:
		tex = make_icon(def.color if def != null else FALLBACK_COLOR)
	_cache[item_id] = tex
	return tex


## True when the icon is generated, so the view should overlay initials.
static func needs_initials(item_id: String) -> bool:
	var def: ItemDef = Content.get_item(item_id) if Content.has_item(item_id) else null
	return def == null or def.icon_path == "" or not ResourceLoader.exists(def.icon_path)


## First letters of the display name: "Copper Ingot" -> "CI", "Stone" -> "St".
static func initials(item_id: String) -> String:
	return initials_of(Content.item_name(item_id))


static func initials_of(display_name: String) -> String:
	var words := display_name.replace("_", " ").strip_edges().split(" ", false)
	if words.is_empty():
		return "?"
	if words.size() == 1:
		var w: String = words[0]
		return w.substr(0, 1).to_upper() + w.substr(1, 1).to_lower()
	return (words[0] as String).substr(0, 1).to_upper() + (words[1] as String).substr(0, 1).to_upper()


## Cached generated icon for an arbitrary tint (pieces, blueprints).
static func get_tinted_icon(tint: Color) -> Texture2D:
	var key := "tint:" + tint.to_html()
	if not _cache.has(key):
		_cache[key] = make_icon(tint)
	return _cache[key]


## Rounded square with a border and a vertical gradient, tinted by `tint`.
static func make_icon(tint: Color) -> ImageTexture:
	var img := Image.create(ICON_SIZE, ICON_SIZE, false, Image.FORMAT_RGBA8)
	var half := Vector2(ICON_SIZE, ICON_SIZE) * 0.5
	var inner_half := half - Vector2.ONE * CORNER_RADIUS
	var border_col := tint.lightened(BORDER_LIGHTEN)
	for y in ICON_SIZE:
		var t := float(y) / float(ICON_SIZE - 1)
		var body := tint.lightened(TOP_LIGHTEN).lerp(tint.darkened(BOTTOM_DARKEN), t)
		for x in ICON_SIZE:
			var p := Vector2(x + 0.5, y + 0.5) - half
			var q := p.abs() - inner_half
			var dist := Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - CORNER_RADIUS
			var alpha := clampf(0.5 - dist, 0.0, 1.0)
			if alpha <= 0.0:
				continue
			var edge := clampf(dist + BORDER_WIDTH, 0.0, 1.0)
			var c := body.lerp(border_col, edge)
			c.a = alpha
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


static func clear_cache() -> void:
	_cache.clear()
