class_name PodLights
extends Node3D
## The crashed escape pod's lights (client only), in the pod model frame (origin on the ground under
## the cabin floor centre, +Z out of the hatch, tilted with the pod; positions match tools/blender/pod.py).
## Inside: the warm cabin light, a dim fill by the hatch, a red emergency lamp over the hatch and a torn
## ceiling panel whose cut cable now and then sparks and flickers. Outside at night: the knocked-over
## work lamp on the dirt lights the hull and the hatch, and the beacon on the bent mast blinks, so the
## pod reads as home from across the crash site.

const CABIN_POS: Vector3 = Vector3(0.0, 2.6, 0.0)
const CABIN_COLOR: Color = Color(1.0, 0.86, 0.68)
const CABIN_ENERGY: float = 1.2
const CABIN_RANGE: float = 5.0
## A dim fill by the hatch so the doorway side of the cabin isn't black.
const FILL_POS: Vector3 = Vector3(0.0, 1.6, 1.4)
const FILL_ENERGY: float = 0.45
const FILL_RANGE: float = 3.0
## Red emergency lamp over the hatch, inside (a steady accent).
const EMERGENCY_POS: Vector3 = Vector3(0.0, 2.6, 1.95)
const EMERGENCY_COLOR: Color = Color(1.0, 0.18, 0.1)
const EMERGENCY_ENERGY: float = 0.7
const EMERGENCY_RANGE: float = 3.2
## The cut cable hanging out of the torn ceiling panel: a short burst of flicker (and sparks) every
## FLICKER_GAP seconds (random in the range), each burst FLICKER_FLASHES flashes long.
const SPARK_POS: Vector3 = Vector3(-1.65, 2.2, -0.89)
const SPARK_COLOR: Color = Color(0.85, 0.9, 1.0)
const SPARK_ENERGY: float = 1.1
const SPARK_RANGE: float = 3.5
const FLICKER_GAP: Vector2 = Vector2(5.0, 14.0)
const FLICKER_FLASHES: Vector2i = Vector2i(2, 5)
const FLASH_TIME: Vector2 = Vector2(0.03, 0.09)
const SPARK_AMOUNT: int = 10
const SPARK_LIFETIME: float = 0.5
const SPARK_SIZE: float = 0.025
## Work lamp on the ground outside (placed by PoiBuilder, which passes its transform): cone and reach.
const WORK_ANGLE_DEG: float = 40.0
const WORK_COLOR: Color = Color(1.0, 0.88, 0.7)
const WORK_ENERGY: float = 5.0
const WORK_RANGE: float = 12.0
const BEACON_POS: Vector3 = Vector3(1.2, 5.23, -1.05)
const BEACON_COLOR: Color = Color(1.0, 0.3, 0.15)
const BEACON_ENERGY: float = 2.0
const BEACON_RANGE: float = 10.0
## Blink: fade out, flash back, pause (seconds).
const BEACON_BLINK: Vector3 = Vector3(0.7, 0.12, 0.9)
## Night glow (GameEnvironment.get_night_glow) above which the outside lights are on.
const NIGHT_ON: float = 0.05

var _env: GameEnvironment
var _work_xf: Transform3D = Transform3D.IDENTITY
var _work: SpotLight3D
var _beacon: OmniLight3D
var _spark_light: OmniLight3D
var _sparks: GPUParticles3D
var _blink: Tween
var _night: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _next_burst: float = 0.0
var _flashes_left: int = 0
var _flash_timer: float = 0.0


## `work_light` = where the ground work lamp sits and aims (-Z), in this node's parent frame.
func setup(env: GameEnvironment, work_light: Transform3D = Transform3D.IDENTITY) -> void:
	_env = env
	_work_xf = work_light


func _ready() -> void:
	name = "PodLights"
	_rng.randomize()
	_omni(CABIN_POS, CABIN_COLOR, CABIN_ENERGY, CABIN_RANGE, "CabinLight")
	_omni(FILL_POS, CABIN_COLOR, FILL_ENERGY, FILL_RANGE, "FillLight")
	_omni(EMERGENCY_POS, EMERGENCY_COLOR, EMERGENCY_ENERGY, EMERGENCY_RANGE, "EmergencyLight")
	_spark_light = _omni(SPARK_POS, SPARK_COLOR, 0.0, SPARK_RANGE, "SparkLight")
	_sparks = _make_sparks()
	_next_burst = _rng.randf_range(FLICKER_GAP.x, FLICKER_GAP.y)
	_work = SpotLight3D.new()
	_work.name = "WorkLight"
	_work.light_color = WORK_COLOR
	_work.light_energy = WORK_ENERGY
	_work.spot_range = WORK_RANGE
	_work.spot_angle = WORK_ANGLE_DEG
	# Integrated GPUs skip this shadow: it stacked with the flashlight's at night on the owner's Iris Plus.
	_work.shadow_enabled = RenderingServer.get_video_adapter_type() != RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU
	_work.transform = _work_xf
	add_child(_work)
	_beacon = _omni(BEACON_POS, BEACON_COLOR, BEACON_ENERGY, BEACON_RANGE, "BeaconLight")
	if _env != null:
		_env.night_glow_changed.connect(_on_night_glow)
		_on_night_glow(_env.get_night_glow())
	else:
		_set_night(false)


func is_night_mode() -> bool:
	return _night


func _process(delta: float) -> void:
	if _flashes_left > 0:
		_flash_timer -= delta
		if _flash_timer <= 0.0:
			_flashes_left -= 1
			var on := _flashes_left % 2 == 1
			_spark_light.light_energy = SPARK_ENERGY * _rng.randf_range(0.5, 1.0) if on else 0.0
			_flash_timer = _rng.randf_range(FLASH_TIME.x, FLASH_TIME.y)
		return
	_next_burst -= delta
	if _next_burst <= 0.0:
		_next_burst = _rng.randf_range(FLICKER_GAP.x, FLICKER_GAP.y)
		_flashes_left = _rng.randi_range(FLICKER_FLASHES.x, FLICKER_FLASHES.y) * 2
		_flash_timer = 0.0
		_sparks.restart()


func _on_night_glow(amount: float) -> void:
	_set_night(amount > NIGHT_ON)


func _set_night(night: bool) -> void:
	if night == _night and _work.visible == night:
		return
	_night = night
	_work.visible = night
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


## A one-shot shower of hot sparks falling from the cut cable (restarted on every flicker burst).
func _make_sparks() -> GPUParticles3D:
	var pmat := ParticleProcessMaterial.new()
	pmat.direction = Vector3.DOWN
	pmat.spread = 60.0
	pmat.initial_velocity_min = 0.6
	pmat.initial_velocity_max = 1.6
	pmat.gravity = Vector3(0.0, -9.8, 0.0)
	pmat.scale_min = 0.5
	pmat.scale_max = 1.0
	var qm := StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.albedo_color = Color(1.0, 0.8, 0.45)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * SPARK_SIZE
	quad.material = qm
	var p := GPUParticles3D.new()
	p.name = "Sparks"
	p.amount = SPARK_AMOUNT
	p.lifetime = SPARK_LIFETIME
	p.one_shot = true
	p.explosiveness = 0.8
	p.emitting = false
	p.process_material = pmat
	p.draw_pass_1 = quad
	p.position = SPARK_POS
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.add_to_group(GameEnvironment.PARTICLE_GROUP)
	add_child(p)
	return p
