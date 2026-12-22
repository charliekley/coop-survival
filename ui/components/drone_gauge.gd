class_name DroneGauge
extends PanelContainer
## The readout while the local player flies a recon drone: height, distance, battery with the time left, link
## and heat, one line of warning, and the controls. Same plate as VehicleGauge. Reads ten times a second.

const INTERVAL_S := 0.1
const HINT_KEYS: Array[Array] = [["move_forward,move_left,move_back,move_right", "Fly"], ["jump", "Up"], ["crouch", "Down"],
	["sprint", "Fast"], ["flashlight", "Light"], ["ping", "Ping"], ["interact", "Let go, it flies back"]]
const SHORT_HINTS: Array[String] = ["flashlight", "interact"]
const HINT_SECONDS := 20.0
const FONT := 30
const PADDING := 10
const WIDTH := 236.0
const HEAT_SHOWN := 0.02
const HEAT_WARN := 0.35
const HURT_SHOWN_S := 4.0
const WIND_SHOWN := 2.0
const WARN_SLACK := 0.06

var world: World
var _drone: Drone
var _wait: float = 0.0
var _hint_left: float = 0.0
var _hurt_left: float = 0.0
var _health: float = -1.0
var _height: Label
var _distance: Label
var _battery: StatBar
var _signal: StatBar
var _heat: StatBar
var _note: Label
var _hints: Label
var _was_weak: bool = false
var _heard_tags: int = 0
## Link quality at the last reading (DroneOverlay reads it).
var quality: float = 1.0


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
	head.add_theme_constant_override(&"separation", 18)
	box.add_child(head)
	_height = _figure(head, "Height")
	_distance = _figure(head, "Distance")
	_battery = _bar(box, "Battery", UiStyle.COLOR_TEAL)
	_signal = _bar(box, "Signal", UiStyle.COLOR_TEXT)
	_heat = _bar(box, "Heat", UiStyle.COLOR_AMBER)
	_note = UiStyle.label("", UiStyle.VARIATION_WARN)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.custom_minimum_size.x = WIDTH - PADDING * 2.0   # or it wraps every letter before the first layout
	box.add_child(_note)
	_hints = UiStyle.label("", UiStyle.VARIATION_SMALL)
	box.add_child(_hints)


func _figure(parent: Control, caption: String) -> Label:
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 0)
	parent.add_child(col)
	col.add_child(UiStyle.label(caption, UiStyle.VARIATION_DIM))
	var value := UiStyle.label("0 m")
	value.add_theme_font_size_override(&"font_size", FONT)
	col.add_child(value)
	return value


func _bar(parent: Control, caption: String, color: Color) -> StatBar:
	var b := StatBar.new()
	parent.add_child(b)
	b.setup(caption, color)
	b.set_bar_width(WIDTH - PADDING * 2.0 - b.get_chrome_width())
	return b


func setup(p_world: World) -> void:
	world = p_world


func get_note() -> String:
	return _note.text


func _process(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0 or world == null or world.power == null:
		return
	_wait = INTERVAL_S
	refresh()


func refresh() -> void:
	var now := world.power.drones.get_local_drone()
	if now != _drone or (now != null) != visible:
		_drone = now
		visible = now != null
		_hint_left = HINT_SECONDS
		_hurt_left = 0.0
		_health = -1.0
		_was_weak = false
		_heard_tags = world.power.drones.tags_added
		_hints.text = _hint_text(false)
	var player := world.get_local_player()
	if now == null or player == null:
		return
	if _hint_left > 0.0:
		_hint_left -= INTERVAL_S
		if _hint_left <= 0.0:
			_hints.text = _hint_text(true)
	var health := float(world.survival.get_local_stats().get("health", 0.0))
	if _health >= 0.0 and health < _health - 0.01:
		_hurt_left = HURT_SHOWN_S
	_health = health
	_hurt_left = maxf(0.0, _hurt_left - INTERVAL_S)
	var service := world.power.drones
	quality = service.signal_of(now)
	_height.text = "%d m" % roundi(maxf(0.0, now.altitude()))
	_distance.text = "%d m" % roundi(now.global_position.distance_to(player.global_position))
	var left := seconds_left(now, service.config)
	_battery.set_value(now.charge, 1.0, "%d:%02d" % [left / 60, left % 60])
	_signal.set_value(quality, 1.0, "%d%%" % roundi(quality * 100.0))
	_heat.visible = now.heat > HEAT_SHOWN
	_heat.set_value(now.heat, 1.0, "%d%%" % roundi(now.heat * 100.0))
	_note.text = _note_for(now)
	_chirp(service)
	_note.visible = _note.text != ""


## A soft tone for something newly tagged, and one when the link starts to go.
func _chirp(service: DroneService) -> void:
	if service.tags_added != _heard_tags:
		_heard_tags = service.tags_added
		Sfx.play_ui(self, "drone_tag")
	var weak := quality < service.config.warn_signal
	if weak and not _was_weak:
		Sfx.play_ui(self, "drone_warn")
	# Some slack, so that hovering on the limit does not repeat it.
	_was_weak = weak or (_was_weak and quality < service.config.warn_signal + WARN_SLACK)


## Flying time left at an easy pace.
static func seconds_left(d: Drone, config: DroneConfig) -> int:
	return int(d.charge * config.capacity / (config.hover_watts + config.cruise_watts))


## The one thing to know now, worst first. The body comes before the machine.
func _note_for(d: Drone) -> String:
	var config := world.power.drones.config
	if _hurt_left > 0.0:
		return "You are being hurt. %s to let go" % ControlsList.keys_for("interact")
	if quality <= 0.0:
		return "Link lost"
	if d.heat > HEAT_WARN:
		return "Overheating. Get out of the hot air"
	if quality < config.warn_signal:
		return "Weak signal. Turn back"
	if d.charge < config.low_charge:
		return "Battery low"
	if world.power.drones.wind_at(d.global_position).length() > WIND_SHOWN:
		return "Strong wind"
	return ""


func _hint_text(short: bool) -> String:
	var lines := PackedStringArray()
	for e: Array in HINT_KEYS:
		if not short or SHORT_HINTS.has(str(e[0])):
			lines.append("%s   %s" % [ControlsList.row_keys(str(e[0])), e[1]])
	return "\n".join(lines)
