class_name PodLights
extends Node3D
## The escape pod's lights (client only), in the pod frame (origin on the ground at the pod centre,
## +Z out of the hatch; positions match tools/blender/pod.py). The cabin light is always on; at night
## the floodlight over the hatch lights the ramp and the beacon on the mast blinks, so the pod reads
## as home from across the crash site.

const CABIN_POS: Vector3 = Vector3(0.0, 2.6, 0.0)
const CABIN_COLOR: Color = Color(1.0, 0.86, 0.68)
const CABIN_ENERGY: float = 1.4
const CABIN_RANGE: float = 5.0
## A dim fill by the hatch so the doorway side of the cabin isn't black.
const FILL_POS: Vector3 = Vector3(0.0, 1.6, 1.4)
const FILL_ENERGY: float = 0.5
const FILL_RANGE: float = 3.0
const FLOOD_POS: Vector3 = Vector3(0.0, 3.1, 2.65)
## Floodlight aim below the horizontal (degrees), cone and reach.
const FLOOD_PITCH_DEG: float = 38.0
const FLOOD_ANGLE_DEG: float = 48.0
const FLOOD_COLOR: Color = Color(1.0, 0.9, 0.74)
const FLOOD_ENERGY: float = 6.0
const FLOOD_RANGE: float = 16.0
const BEACON_POS: Vector3 = Vector3(0.55, 5.7, -0.35)
const BEACON_COLOR: Color = Color(1.0, 0.3, 0.15)
const BEACON_ENERGY: float = 2.0
const BEACON_RANGE: float = 10.0
## Blink: fade out, flash back, pause (seconds).
const BEACON_BLINK: Vector3 = Vector3(0.7, 0.12, 0.9)
## Night glow (GameEnvironment.get_night_glow) above which the outside lights are on.
const NIGHT_ON: float = 0.05

var _env: GameEnvironment
var _flood: SpotLight3D
var _beacon: OmniLight3D
var _blink: Tween
var _night: bool = false


func setup(env: GameEnvironment) -> void:
	_env = env


func _ready() -> void:
	name = "PodLights"
	_omni(CABIN_POS, CABIN_COLOR, CABIN_ENERGY, CABIN_RANGE, "CabinLight")
	_omni(FILL_POS, CABIN_COLOR, FILL_ENERGY, FILL_RANGE, "FillLight")
	_flood = SpotLight3D.new()
	_flood.name = "Floodlight"
	_flood.light_color = FLOOD_COLOR
	_flood.light_energy = FLOOD_ENERGY
	_flood.spot_range = FLOOD_RANGE
	_flood.spot_angle = FLOOD_ANGLE_DEG
	_flood.shadow_enabled = true
	_flood.position = FLOOD_POS
	# SpotLight3D shines down its -Z: turn it to face out of the hatch (+Z), then tip it down.
	_flood.basis = Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, -deg_to_rad(FLOOD_PITCH_DEG))
	add_child(_flood)
	_beacon = _omni(BEACON_POS, BEACON_COLOR, BEACON_ENERGY, BEACON_RANGE, "BeaconLight")
	if _env != null:
		_env.night_glow_changed.connect(_on_night_glow)
		_on_night_glow(_env.get_night_glow())
	else:
		_set_night(false)


func is_night_mode() -> bool:
	return _night


func _on_night_glow(amount: float) -> void:
	_set_night(amount > NIGHT_ON)


func _set_night(night: bool) -> void:
	if night == _night and _flood.visible == night:
		return
	_night = night
	_flood.visible = night
	_beacon.visible = night
	if _blink != null:
		_blink.kill()
		_blink = null
	if night:
		_blink = _beacon.create_tween().set_loops()
		_blink.tween_property(_beacon, "light_energy", 0.0, BEACON_BLINK.x)
		_blink.tween_property(_beacon, "light_energy", BEACON_ENERGY, BEACON_BLINK.y)
		_blink.tween_interval(BEACON_BLINK.z)


func _omni(pos: Vector3, color: Color, energy: float, light_range: float, node_name: String) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.name = node_name
	l.light_color = color
	l.light_energy = energy
	l.omni_range = light_range
	l.shadow_enabled = false
	l.position = pos
	add_child(l)
	return l
