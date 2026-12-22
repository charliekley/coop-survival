class_name AftermathView
extends Node3D
## The sites of AftermathService in the world: solids and things to use on every peer, meshes, lamps and
## sounds only where the world shows visuals. It holds no state; `refresh()` makes it match the service.

## Id -> [site, prop it hangs on, centre, size] of everything to press E on.
const TARGETS: Dictionary = {
	"door": ["landing", "Shutter", Vector3(0.55, 1.75, 1.66), Vector3(0.9, 1.1, 0.14)],
	"bin": ["landing", "Bench", Vector3(-0.82, 0.98, 0.02), Vector3(0.72, 0.36, 0.92)],
	"finished": ["landing", "Bench", Vector3(0.82, 0.98, 0.02), Vector3(0.72, 0.36, 0.92)],
	"larder": ["landing", "Larder", Vector3(0, 0.95, 0.05), Vector3(1.5, 1.0, 0.6)],
	"tray": ["landing", "Tray", Vector3(0, 0.8, 0), Vector3(1.0, 0.4, 0.72)],
	"pipe": ["overflow", "Pipe", Vector3(0, 1.5, -0.6), Vector3(1.1, 1.8, 2.4)],
	"basket": ["overflow", "Basket", Vector3(0, 0.2, 0), Vector3(0.9, 0.5, 0.9)],
	"hook": ["overflow", "Pipe", Vector3(1.95, 1.3, 0.4), Vector3(0.8, 1.7, 0.9)],
	"lever_ring": ["ring", "Lever", Vector3(0, 0.6, 0), Vector3(0.4, 1.3, 0.4)],
	"lever_cave": ["cave", "Lever", Vector3(0, 0.6, 0), Vector3(0.4, 1.3, 0.4)],
	"call_ring": ["ring", "Tank", Vector3(0, 1.3, 0.05), Vector3(0.95, 2.4, 0.95)],
	"call_cave": ["cave", "Tank", Vector3(0, 1.3, 0.05), Vector3(0.95, 2.4, 0.95)],
	"car_basket": ["ring", "Basket", Vector3(0, 0.2, 0), Vector3(0.9, 0.5, 0.9)],
}
## Site -> [part, position in the site frame, yaw (degrees), keeps the site's height].
const LANDING: Array[Array] = [
	["Slab", Vector3.ZERO, 0.0, true], ["Car", Vector3.ZERO, 0.0, true], ["Shutter", Vector3.ZERO, 0.0, true],
	["Bench", Vector3(-3.9, 0, 2.9), 38.0, false], ["Larder", Vector3(4.0, 0, 2.2), -42.0, false],
	["Tray", Vector3(2.75, 0, 4.0), -28.0, false], ["Tally", Vector3(-4.3, 0, 0.4), 72.0, false],
	["Boots", Vector3(3.55, 0, -0.9), 90.0, false], ["Mast", Vector3(-3.6, 0, -3.3), 0.0, false],
]
const OVERFLOW: Array[Array] = [["Pipe", Vector3.ZERO, 0.0, true], ["Basket", Vector3(0.1, 0.35, 0.78), 0.0, true]]
const STATION: Array[Array] = [
	["Slab", Vector3.ZERO, 0.0, true], ["Tank", Vector3(-3.5, 0, 1.3), 25.0, false], ["Car", Vector3.ZERO, 0.0, true],
	["Lever", Vector3(1.0, 0.48, 0.9), 0.0, true], ["Spanner", Vector3(1.0, 0.62, 0.98), 0.0, true],
]
## Only at the stone ring: where the crew got out.
const HOMECOMING: Array[Array] = [["Tally", Vector3(3.9, 0, 0.6), -72.0, false], ["Boots", Vector3(-3.6, 0, -1.4), 90.0, false],
	["Basket", Vector3(3.1, 0, 2.9), 0.0, false]]
const CAR_FLOOR := 0.48
const CAR_LAMP := Vector3(0, 2.8, 0)
const LAMP_COLOR := Color(1.0, 0.78, 0.5)
const MAST_LAMP := Vector3(0, 6.4, 0)
const COOL := Color(0.45, 0.85, 0.85)
## The counterweight's float runs between these heights in front of the tank.
const FLOAT_LOW := 0.5
const FLOAT_HIGH := 2.15
const WISH_SIZE := 2.2
const KNOCK_S := 0.42
const ANSWER_DELAY_S := 1.15
const VIEW_STEP_S := 0.2
const FADE_HOLD_S := 0.55
## The clutch washed up at the glowing pool.
const DROWNED_RADIUS := 11.0
const DROWNED_COUNT := 3
const DROWNED_SIZE := 1.7
const NOTHING := ""

var service: AftermathService
## Site id -> {part name -> Node3D}.
var _parts: Dictionary = {}
var _root: Node3D
var _built := "{}"
var _bowls: Array[Node3D] = []
var _wish_model: Node3D
var _wish_shown := NOTHING
var _step := 0.0
## [seconds left, sound position] of knocks still to be heard.
var _knocks: Array[Array] = []
var _fade: ColorRect


func setup(p_service: AftermathService) -> void:
	service = p_service


static func in_car(local: Vector3, grow := 0.0) -> bool:
	return absf(local.x) < 1.5 + grow and absf(local.z) < 1.62 + grow and local.y > 0.1 and local.y < 3.2


static func _layout(site: String) -> Array[Array]:
	match site:
		"landing":
			return LANDING
		"overflow":
			return OVERFLOW
		"ring":
			var out := STATION.duplicate()
			out.append_array(HOMECOMING)
			return out
	return STATION


## World position of a target (the host checks reach against it).
static func target_position(s: AftermathService, id: String) -> Vector3:
	var t: Array = TARGETS[id]
	for e: Array in _layout(str(t[0])):
		if e[0] == t[1]:
			var site: Transform3D = s.sites[t[0]]
			var at := site * (e[1] as Vector3)
			if not e[3]:
				at.y = s.world.get_height(at.x, at.z) + (e[1] as Vector3).y
			return at + site.basis * (Basis(Vector3.UP, deg_to_rad(e[2])) * (t[2] as Vector3))
	return Vector3.INF


# --- Matching the state ----------------------------------------------------------------------------------------

func refresh() -> void:
	if service == null or service.world == null or not is_inside_tree():
		return
	var want := JSON.stringify(service.serialize()["sites"])
	if want != _built:
		_rebuild()
		_built = want
	if service.sites.has("landing"):
		_show_landing()
	if service.sites.has("overflow"):
		_show_overflow()
	if service.sites.has("ring"):
		_show_line()


func _rebuild() -> void:
	var grass := service.world.environment.get_grass()
	if is_instance_valid(_root):
		if grass != null:
			for c: Vector3 in _root.get_meta("bare", []):
				grass.restore_spot(c.x, c.y)
		_root.name = "Gone"
		_root.queue_free()
	_parts.clear()
	_bowls.clear()
	_knocks.clear()
	_wish_model = null
	_wish_shown = NOTHING
	_root = Node3D.new()
	_root.name = "Sites"
	add_child(_root)
	var bare: Array[Vector3] = []
	for id: String in service.sites:
		var holder := Node3D.new()
		holder.name = id
		_root.add_child(holder)
		var site := service.sites[id]
		_parts[id] = {}
		for e: Array in _layout(id):
			var node := StorySites.prop(service.world, holder, site, e[0], e[1], e[2], e[3])
			_parts[id][e[0]] = node
			if e[0] in ["Slab", "Bench", "Larder", "Pipe", "Boots", "Tray", "Tank"]:
				bare.append(Vector3(node.position.x, node.position.z, 3.3 if e[0] == "Slab" else (2.2 if e[0] == "Pipe" else 1.0)))
	for id: String in TARGETS:
		var t: Array = TARGETS[id]
		if _parts.has(t[0]) and _parts[t[0]].has(t[1]):
			StorySites.target(_parts[t[0]][t[1]], id, t[2], t[3], _prompt.bind(id), _on_use)
	_root.set_meta("bare", bare)
	if service.world.wants_visuals():
		_dress(bare)
		if grass != null:
			for c: Vector3 in bare:
				grass.clear_spot(c.x, c.y, c.z)
		DetailCulling.follow_preset(service.world, [_root] as Array[Node])


## Lamps and the small parts that only clients need.
func _dress(bare: Array[Vector3]) -> void:
	if _parts.has("landing"):
		StorySites.lamp(_parts["landing"]["Car"], CAR_LAMP, LAMP_COLOR, 1.3, 5.5)
		StorySites.lamp(_parts["landing"]["Mast"], MAST_LAMP, LAMP_COLOR, 1.8, 11.0, 70.0)
		StorySites.lamp(_parts["landing"]["Tray"], Vector3(0.05, 1.15, 0.0), LAMP_COLOR, 0.7, 1.8, 18.0)
		PropModel.add_part(_parts["landing"]["Tray"], StorySites.MODEL, "Eggs")
		PropModel.add_part(_parts["landing"]["Tray"], StorySites.MODEL, "Shells")
		for i in service.config.bowls:
			var bowl := PropModel.add_part(_parts["landing"]["Larder"], StorySites.MODEL, "Bowl",
				Vector3((i % 3 - 1) * 0.42, 0.545 + 0.44 * (i / 3), 0.05))
			_bowls.append(bowl)
		_lay_drowned(bare)
	if _parts.has("overflow"):
		StorySites.lamp(_parts["overflow"]["Pipe"], Vector3(0, 1.0, 0.6), COOL, 0.5, 3.5, 22.0)
	for id: String in AftermathService.STATIONS:
		if _parts.has(id):
			StorySites.lamp(_parts[id]["Car"], CAR_LAMP, LAMP_COLOR, 1.3, 5.5)
			PropModel.add_part(_parts[id]["Tank"], StorySites.MODEL, "Float", Vector3(0, FLOAT_HIGH, 0.36))


## The clutch the flood washed up along the glowing pool.
func _lay_drowned(bare: Array[Vector3]) -> void:
	var pool := service.world.environment.get_poi("glow_pool")
	var site := service.sites["landing"].origin
	var first := atan2(site.z - pool.z, site.x - pool.x)
	for i in DROWNED_COUNT:
		var a := first + (i - 1) * 0.62
		var at := pool + Vector3(cos(a), 0, sin(a)) * DROWNED_RADIUS
		var t := StorySites.facing(Vector3(at.x, 0, at.z), Vector3(pool.x, 0, pool.z))
		StorySites.prop(service.world, _root, t, "Drowned", Vector3.ZERO, 0.0, false, false).scale = Vector3.ONE * DROWNED_SIZE
		for side: float in [-1.6, 0.0, 1.6]:
			var c := t * Vector3(side, 0, 0)
			bare.append(Vector3(c.x, c.z, 1.1))


func _show_landing() -> void:
	for i in _bowls.size():
		_bowls[i].visible = i < service.bowls
	var tray: Node3D = _parts["landing"]["Tray"]
	var eggs := tray.get_node_or_null("Eggs") as Node3D
	var shells := tray.get_node_or_null("Shells") as Node3D
	if eggs != null and shells != null:
		eggs.visible = not service.hatched
		shells.visible = service.hatched


func _show_overflow() -> void:
	var on := service.parcels_waiting > 0 or not service.outbox.is_empty()
	StorySites.set_present(_parts["overflow"]["Basket"], on)
	var want := service.current_wish()
	var shown := NOTHING if service.wish_sent or want.is_empty() else str(want[0])
	if shown == _wish_shown or not service.world.wants_visuals():
		return
	_wish_shown = shown
	if is_instance_valid(_wish_model):
		_wish_model.queue_free()
	_wish_model = null
	if shown == NOTHING:
		return
	_wish_model = HeldItemModels.build(Content.get_item(shown))
	_wish_model.position = Vector3(1.95, 1.56, 0.6)
	_wish_model.scale = Vector3.ONE * WISH_SIZE
	(_parts["overflow"]["Pipe"] as Node3D).add_child(_wish_model)


func _show_line() -> void:
	for id: String in AftermathService.STATIONS:
		for part: String in ["Car", "Lever", "Spanner"]:
			StorySites.set_present(_parts[id][part], service.car_at == id)
	StorySites.set_present(_parts["ring"]["Basket"], service.parcels_waiting > 0)


# --- Using things ------------------------------------------------------------------------------------------------

func _prompt(player: Player, id: String) -> String:
	var held := player.held_item_id if player != null else ""
	match id:
		"door":
			return "Knock"
		"pipe":
			return "Knock on the pipe"
		"bin":
			if service.config.workshop.has(held):
				return "Leave the %s" % Content.item_name(held).to_lower()
			return "Raw materials  %d/%d" % [service.intake_count(), service.config.intake_cap]
		"finished":
			return "Nothing finished yet" if service.outbox.is_empty() else "Take the finished work"
		"larder":
			if service.is_meal(held) and service.bowls < service.config.bowls:
				return "Leave a meal for the crew"
			return "Crew meals  %d/%d" % [service.bowls, service.config.bowls]
		"tray":
			if service.hatched:
				return "Empty shells"
			if service.egg_watered:
				return "The jacket is damp"
			return "Water the eggs" if service.config.egg_water.has(held) else "The jacket is dry"
		"basket", "car_basket":
			return "Take the basket"
		"hook":
			var want := service.current_wish()
			if service.wish_sent or want.is_empty():
				return "The hook is empty"
			var item := "%d %s" % [int(want[1]), Content.item_name(str(want[0])).to_lower()]
			var inv := service.world.inventory.get_local_inventory()
			return "Send down " + item if inv != null and inv.count_of(str(want[0])) >= int(want[1]) else "They ask for " + item
		"lever_ring", "lever_cave":
			return "Release the brake" if service.tank_fill() >= 1.0 else "Counterweight filling"
		"call_ring", "call_cave":
			var here := str(TARGETS[id][0])
			if service.car_at == here:
				return "Counterweight"
			return "Call the car" if service.tank_fill() >= 1.0 else "Counterweight filling"
	return ""


func _on_use(player: Player, id: String) -> void:
	service.request_use(id, player.held_item_id if player != null else "")


# --- Sound and motion ---------------------------------------------------------------------------------------------

## Two knocks, and after a breath the same two from the other side.
func knock(id: String) -> void:
	if not service.world.wants_visuals() or not service.sites.has(str(TARGETS[id][0])):
		return
	var at := target_position(service, id)
	var below := at + Vector3(0, -2.5, 0)
	_knocks = [[0.0, at], [KNOCK_S, at], [KNOCK_S + ANSWER_DELAY_S, below], [KNOCK_S * 2.0 + ANSWER_DELAY_S, below]]


## The car leaves: riders see the dark of the shaft, others hear it go.
func depart(station: String) -> void:
	if not service.world.wants_visuals():
		return
	Sfx.play_3d(self, "drive_press_on", service.sites[station] * Vector3(0, 1, 0))
	var me := service.world.get_local_player()
	if me == null or not in_car(service.sites[station].affine_inverse() * me.global_position):
		return
	if not is_instance_valid(_fade):
		var layer := CanvasLayer.new()
		layer.name = "Shaft"
		add_child(layer)
		_fade = ColorRect.new()
		_fade.color = Color.BLACK
		_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
		layer.add_child(_fade)
	_fade.modulate.a = 0.0
	_fade.visible = true
	var tween := _fade.create_tween()
	tween.tween_property(_fade, "modulate:a", 1.0, service.config.ride_fade_s * 0.7)
	tween.tween_interval(service.config.ride_fade_s * 0.3 + FADE_HOLD_S)
	tween.tween_property(_fade, "modulate:a", 0.0, service.config.ride_fade_s)
	tween.tween_callback(_fade.hide)


func _process(delta: float) -> void:
	if not _knocks.is_empty():
		for k: Array in _knocks:
			k[0] = float(k[0]) - delta
		while not _knocks.is_empty() and float(_knocks[0][0]) <= 0.0:
			Sfx.play_3d(self, "gather_rock", _knocks[0][1])
			_knocks.pop_front()
	_step += delta
	if _step < VIEW_STEP_S or service == null or not service.sites.has("ring") or not service.world.wants_visuals():
		return
	_step = 0.0
	var y := lerpf(FLOAT_LOW, FLOAT_HIGH, service.tank_fill())
	for id: String in AftermathService.STATIONS:
		var mark := (_parts[id]["Tank"] as Node3D).get_node_or_null("Float") as Node3D
		if mark != null:
			mark.position.y = y
