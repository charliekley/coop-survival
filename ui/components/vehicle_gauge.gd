class_name VehicleGauge
extends PanelContainer
## The readout while the local player sits in a vehicle: speed, battery with the distance it is good for,
## hull, and the controls (live key names). Hidden on foot. Reads the vehicle ten times a second.

const INTERVAL_S := 0.1
const HINT_KEYS: Array[Array] = [["move_forward,move_left,move_back,move_right", "Drive"], ["jump", "Brake"],
	["sprint", "Boost"], ["flashlight", "Headlight"], ["rotate_piece", "Panel"], ["secondary", "Chase view"], ["interact", "Get out"]]
const SHORT_HINTS: Array[String] = ["rotate_piece", "interact"]
const PASSENGER_HINTS: Array[String] = ["rotate_piece", "secondary", "interact"]
## All controls show this long after sitting down; then only how to open the panel and get out.
const HINT_SECONDS := 20.0
const SPEED_FONT := 34
const PADDING := 10
const WIDTH := 236.0

var world: World
var _vehicle: Vehicle
var _wait: float = 0.0
var _hint_left: float = 0.0
var _title: Label
var _speed: Label
var _note: Label
var _battery: StatBar
var _hull: StatBar
var _hints: Label


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	custom_minimum_size.x = WIDTH
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.02, 0.055, 0.085, 0.72)
	fill.set_corner_radius_all(6)
	fill.set_content_margin_all(PADDING)
	add_theme_stylebox_override(&"panel", fill)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override(&"separation", 3)
	add_child(box)
	var head := HBoxContainer.new()
	box.add_child(head)
	_speed = UiStyle.label("0")
	_speed.add_theme_font_size_override(&"font_size", SPEED_FONT)
	head.add_child(_speed)
	var side := VBoxContainer.new()
	side.add_theme_constant_override(&"separation", 0)
	side.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(side)
	_title = UiStyle.label("", UiStyle.VARIATION_SMALL)
	side.add_child(_title)
	side.add_child(UiStyle.label("km/h", UiStyle.VARIATION_DIM))
	_battery = StatBar.new()
	box.add_child(_battery)
	_battery.setup("Battery", UiStyle.COLOR_TEAL)
	_hull = StatBar.new()
	box.add_child(_hull)
	_hull.setup("Hull", UiStyle.COLOR_TEXT)
	for b: StatBar in [_battery, _hull]:
		b.set_bar_width(WIDTH - PADDING * 2.0 - b.get_chrome_width())
	_note = UiStyle.label("", UiStyle.VARIATION_WARN)
	box.add_child(_note)
	_hints = UiStyle.label("", UiStyle.VARIATION_SMALL)
	box.add_child(_hints)


func setup(p_world: World) -> void:
	world = p_world


func get_vehicle() -> Vehicle:
	return _vehicle if is_instance_valid(_vehicle) else null


func _process(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0 or world == null or world.power == null:
		return
	_wait = INTERVAL_S
	refresh()


func refresh() -> void:
	var now := world.power.vehicles.get_local_vehicle()
	if now != _vehicle or (now != null) != visible:
		_vehicle = now
		visible = now != null
		if now != null:
			_title.text = now.tuning.display_name
			_hint_left = HINT_SECONDS
			_hints.text = _hint_text(now, false)
	if now == null:
		return
	if _hint_left > 0.0:
		_hint_left -= INTERVAL_S
		if _hint_left <= 0.0:
			_hints.text = _hint_text(now, true)
	_speed.text = str(roundi(now.get_speed() * 3.6))
	_battery.set_value(now.progress, 1.0, range_text(now))
	_hull.set_value(now.hull, 1.0, "%d%%" % roundi(now.hull * 100.0))
	_note.text = note_for(now)
	_note.visible = _note.text != ""


## "1.4 km" / "380 m" left at an easy pace.
static func range_text(v: Vehicle) -> String:
	var metres := v.get_range()
	return "%.1f km" % (metres / 1000.0) if metres >= 1000.0 else "%d m" % (int(metres / 10.0) * 10)


static func note_for(v: Vehicle) -> String:
	if v.hull <= 0.0:
		return "Hull failed. Crawling home"
	if v.progress <= 0.0:
		return "Battery flat. Crawling home"
	if v.is_leaving():
		return "Stopping"
	return v.hold_reason()


func _hint_text(v: Vehicle, short: bool) -> String:
	var driving := v.get_driver() == world.local_player_key()
	var lines := PackedStringArray()
	for e: Array in HINT_KEYS:
		var action := str(e[0])
		if short and not SHORT_HINTS.has(action):
			continue
		if not driving and not PASSENGER_HINTS.has(action):
			continue
		if action == "sprint" and v.tuning.boost_speed <= v.tuning.top_speed:
			continue
		var keys := ControlsList.row_keys(action).replace("Right Mouse", "RMB")
		lines.append("%s   %s" % [keys, e[1]])
	return "\n".join(lines)
