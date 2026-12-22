class_name CrawlerVisual
extends VehicleVisual
## The Mule's looks: six wheels, clear windows, a hatch that folds, and one soft cabin light.

const HATCH_SPEED := 1.6
const HATCH_SHUT := -PI * 0.5
const GLASS := Color(0.55, 0.75, 0.8, 0.13)
const CABIN_LIGHT := Color(1.0, 0.9, 0.76)
const CABIN_RANGE := 4.6
const CABIN_ENERGY := 1.3
const CABIN_FADE := 28.0

static var _glass: StandardMaterial3D

var _hatch: Node3D
var _hatch_angle: float = 0.5
var _cabin_light: OmniLight3D


func _init() -> void:
	model_path = "res://assets/models/vehicles/crawler.glb"
	voice = "vehicle_crawler_run"
	wheel_radius = 0.6
	wheels = PackedVector3Array([Vector3(-1.78, 0.6, -2.35), Vector3(1.78, 0.6, -2.35), Vector3(-1.78, 0.6, -0.1),
		Vector3(1.78, 0.6, -0.1), Vector3(-1.78, 0.6, 2.15), Vector3(1.78, 0.6, 2.15)])
	arm_pivot_x = 1.12
	arm_length = 0.66
	lamp = Vector3(0, 1.25, -3.45)
	steer_angle = 0.4
	rear_steer = -0.25
	travel = 0.34
	lean_scale = 0.4


static func clear_cache() -> void:
	_glass = null


static func glass() -> StandardMaterial3D:
	if _glass == null:
		_glass = StandardMaterial3D.new()
		_glass.albedo_color = GLASS
		_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glass.roughness = 0.08
		_glass.metallic_specular = 0.8
		_glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _glass


func _build(parts: Dictionary) -> void:
	super._build(parts)
	var panes := _add_part(_body, parts.get("Glass"), "Glass")
	if panes != null:
		panes.material_override = glass()
		panes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_hatch = Node3D.new()
	_hatch.position = Crawler.HATCH_HINGE
	_body.add_child(_hatch)
	_add_part(_hatch, parts.get("Ramp"), "Ramp")
	_hatch.rotation.x = _hatch_angle


func enter_world() -> void:
	super.enter_world()
	_cabin_light = OmniLight3D.new()
	_cabin_light.light_color = CABIN_LIGHT
	_cabin_light.light_energy = CABIN_ENERGY
	_cabin_light.omni_range = CABIN_RANGE
	_cabin_light.shadow_enabled = false
	_cabin_light.light_specular = 0.05
	_cabin_light.distance_fade_enabled = true
	_cabin_light.distance_fade_begin = CABIN_FADE
	_cabin_light.position = Vector3(0, 2.6, 0.3)
	_body.add_child(_cabin_light)


func _process(delta: float) -> void:
	super._process(delta)
	var mule := vehicle as Crawler
	if mule == null or mule.world == null or _cabin_light == null:
		return
	_cabin_light.visible = mule.progress > 0.0
	var want := mule.ramp_angle if mule.parked else HATCH_SHUT
	if not is_equal_approx(_hatch_angle, want):
		_hatch_angle = move_toward(_hatch_angle, want, HATCH_SPEED * delta)
		_hatch.rotation.x = _hatch_angle
