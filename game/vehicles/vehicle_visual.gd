class_name VehicleVisual
extends Node3D
## How a vehicle looks and sounds: model parts from the .glb, wheels that turn, steer and follow the ground,
## body lean, dust, one headlight and the motor's voice. Reads the vehicle and never changes it. Never built
## headless. Far away or out of view everything but the body's place rests.

const NEAR := 60.0
const WHEEL_REST := 0.12
const LIGHT_RANGE := 34.0
const LIGHT_ANGLE := 38.0
const LIGHT_ENERGY := 11.0
const DUST_MIN_SPEED := 2.5
const DUST_AMOUNT := 44
const DUST_DAY := Color(0.98, 0.89, 0.78)
const DUST_NIGHT := Color(0.07, 0.07, 0.12)
const LEAN_RATE := 7.0
const LEAN_PER_ACCEL := 0.007
const LEAN_MAX := 0.07
const VOICE_IDLE := 0.7
const VOICE_FAST := 1.55
const VOICE_BOOST := 0.25
const VOICE_QUIET_DB := -9.0
const SOUND_START := "vehicle_start"
const SOUND_STOP := "vehicle_stop"
const SOUND_HIT := "vehicle_hit"
const SOUND_LIGHT := "vehicle_switch"

static var _material: ShaderMaterial

@export var model_path: String = "res://assets/models/vehicles/scout.glb"
@export var voice: String = "vehicle_scout_run"
@export var wheel_radius: float = 0.42
@export var wheels: PackedVector3Array = PackedVector3Array([
	Vector3(-0.71, 0.42, -0.9), Vector3(0.71, 0.42, -0.9), Vector3(-0.71, 0.42, 0.9), Vector3(0.71, 0.42, 0.9)])
@export var arm_pivot_x: float = 0.32
@export var arm_length: float = 0.39
@export var bar_pivot: Vector3 = Vector3(0, 1.03, -0.36)
@export var lamp: Vector3 = Vector3(0, 0.75, -1.45)
@export var steer_angle: float = 0.5
@export var travel: float = 0.24
## Steering of the hindmost wheels as a share of the front ones (negative = the other way).
@export var rear_steer: float = 0.0
@export var lean_scale: float = 1.0

var vehicle: Vehicle
var _body: Node3D
var _wheels: Array[Node3D] = []
var _arms: Array[Node3D] = []
var _bar: Node3D
var _drops: PackedFloat32Array = PackedFloat32Array()
var _spin: float = 0.0
var _steer: float = 0.0
var _lean: Vector2 = Vector2.ZERO
var _last_velocity: Vector3 = Vector3.ZERO
var _light: SpotLight3D
var _dust: Array[GPUParticles3D] = []
var _dust_glow: float = 0.0
var _hum: AudioStreamPlayer3D
var _hum_base_db: float = 0.0
var _was_ridden: bool = false
var _was_lit: bool = false
var _was_hull: float = 1.0
var _dirt: float = 0.35
var _meshes: Array[MeshInstance3D] = []
var _glow: float = -1.0
var _probe_turn: int = 0
var _dust_share: float = 1.0
var _local_shadows: bool = false


static func clear_cache() -> void:
	_material = null


## Night 0..1: the daylight shade lift fades out (EnvMaterials).
static func set_night(amount: float) -> void:
	material().set_shader_parameter("night", amount)


static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = load("res://game/vehicles/vehicle.gdshader") as Shader
		_material.set_shader_parameter("detail_noise", PropModel._noise_texture())
	return _material


func setup(p_vehicle: Vehicle) -> void:
	vehicle = p_vehicle
	_body = Node3D.new()
	_body.name = "Lean"
	add_child(_body)
	var parts := PropModel.load_meshes(model_path)
	_build(parts)
	for i in wheels.size():
		_drops.append(0.0)
	# Works at once as a placement ghost and a build portrait.
	_pose_wheels()


## Adds the parts. Subclasses override for other layouts.
func _build(parts: Dictionary) -> void:
	_add_part(_body, parts.get("Body"), "Body")
	if parts.has("Bar"):
		_bar = Node3D.new()
		_bar.position = bar_pivot
		_body.add_child(_bar)
		_add_part(_bar, parts["Bar"], "Bar")
	for at: Vector3 in wheels:
		var arm := Node3D.new()
		arm.position = Vector3(signf(at.x) * arm_pivot_x, at.y + 0.04, at.z)
		add_child(arm)
		_arms.append(arm)
		_add_part(arm, parts.get("Arm"), "Arm")
		var hub := Node3D.new()
		hub.position = at
		add_child(hub)
		_wheels.append(hub)
		_add_part(hub, parts.get("Wheel"), "Wheel")


func _add_part(parent: Node3D, mesh: Variant, part: String) -> MeshInstance3D:
	if not mesh is Mesh:
		return null
	var mi := MeshInstance3D.new()
	mi.name = part
	mi.mesh = mesh
	mi.material_override = material()
	parent.add_child(mi)
	_meshes.append(mi)
	return mi


func _ready() -> void:
	if vehicle != null and vehicle.has_meta("entity_id"):
		top_level = true


## Called once the vehicle is in a world that shows things.
func enter_world() -> void:
	var env := vehicle.world.environment
	if env != null:
		DetailCulling.follow_preset(vehicle.world, [_body])
		env.graphics_applied.connect(_on_graphics)
		_on_graphics(env.graphics)
	for i in 2:
		_dust.append(_make_dust())
		add_child(_dust[i])


func _on_graphics(preset: GraphicsPresetData) -> void:
	_dust_share = preset.particle_density if preset != null else 1.0
	_local_shadows = preset != null and preset.local_shadows and not GpuInfo.is_integrated_gpu()
	if _light != null:
		_light.shadow_enabled = _local_shadows and vehicle.is_driven_here()


func _process(delta: float) -> void:
	if vehicle == null or vehicle.world == null or vehicle.motor == null:
		return
	global_transform = vehicle.get_drawn_transform()
	var camera := get_viewport().get_camera_3d()
	var near := camera != null and camera.global_position.distance_squared_to(global_position) < NEAR * NEAR
	_update_voice(delta, near)
	_update_light()
	if not near:
		if _dust.size() > 0 and _dust[0].emitting:
			_set_dust(0.0)
		return
	var speed := vehicle.get_velocity().dot(-global_basis.z)
	_spin = wrapf(_spin - speed * delta / wheel_radius, -PI, PI)
	var steer := vehicle.motor.steer if vehicle.owns_motion() else vehicle.net_steer
	_steer = lerpf(_steer, steer, 1.0 - exp(-12.0 * delta))
	if absf(speed) > 0.05 or vehicle.is_awake() or vehicle.is_occupied():
		_follow_ground(delta)
		_lean_body(delta)
		_pose_wheels()
	_update_dirt(delta, absf(speed))
	_set_dust(absf(vehicle.get_speed()))


## Each wheel hangs to the ground under it. One ray a frame, in turn.
func _follow_ground(delta: float) -> void:
	_probe_turn = (_probe_turn + 1) % wheels.size()
	for i in wheels.size():
		if i == _probe_turn or i == (_probe_turn + 2) % wheels.size():
			var foot := global_transform * Vector3(wheels[i].x, 0.0, wheels[i].z)
			var ground := vehicle.probe.ground_at(foot.x, foot.z, foot.y + vehicle.tuning.step_height)
			var gap := clampf(ground - foot.y, -travel, travel)
			_drops[i] = lerpf(_drops[i], gap, 1.0 - exp(-22.0 * delta * 2.0))


func _pose_wheels() -> void:
	for i in _wheels.size():
		var at := wheels[i]
		var side := signf(at.x)
		var turn := -_steer * steer_angle * (1.0 if i < 2 else (rear_steer if i >= wheels.size() - 2 else 0.0))
		var b := Basis(Vector3.UP, turn) * Basis(Vector3.RIGHT, _spin)
		if side < 0.0:
			b = b * Basis(Vector3.UP, PI)
		_wheels[i].transform = Transform3D(b, at + Vector3.UP * _drops[i])
		if i < _arms.size():
			var angle := asin(clampf((_drops[i] - 0.04) / arm_length, -0.9, 0.9))
			_arms[i].basis = Basis(Vector3.BACK, angle * side) * (Basis(Vector3.UP, PI) if side < 0.0 else Basis.IDENTITY)
	if _bar != null:
		_bar.basis = Basis(Vector3.UP, -_steer * 0.45)


## The body rolls and pitches a little against acceleration, and rides on the average wheel.
func _lean_body(delta: float) -> void:
	var v := vehicle.get_velocity()
	var accel := (v - _last_velocity) / maxf(delta, 0.001)
	_last_velocity = v
	var local := accel.limit_length(30.0) * global_basis
	var want := Vector2(local.x, local.z) * LEAN_PER_ACCEL * lean_scale
	_lean = _lean.lerp(want.limit_length(LEAN_MAX), 1.0 - exp(-LEAN_RATE * delta))
	_body.basis = Basis.from_euler(Vector3(_lean.y, 0.0, -_lean.x))
	var ride := 0.0
	for d: float in _drops:
		ride += d
	_body.position.y = lerpf(_body.position.y, clampf(ride / maxf(_drops.size(), 1.0), -0.08, 0.08), 1.0 - exp(-10.0 * delta))


func knock(velocity: Vector3) -> void:
	_lean += Vector2(velocity.x, velocity.z).limit_length(1.0) * 0.12
	Sfx.play_3d(self, SOUND_HIT, global_position)


# --- Dust, dirt, light, voice --------------------------------------------------------------------------

func _make_dust() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = DUST_AMOUNT
	p.lifetime = 1.5
	p.local_coords = false
	p.emitting = false
	p.visibility_aabb = AABB(Vector3(-8, -2, -8), Vector3(16, 8, 24))
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3(0, 0.6, 1)
	m.spread = 32.0
	m.initial_velocity_min = 0.6
	m.initial_velocity_max = 2.0
	m.gravity = Vector3(0, 0.25, 0)
	m.damping_min = 0.8
	m.damping_max = 1.6
	m.scale_min = 0.6
	m.scale_max = 1.3
	var grow := CurveTexture.new()
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.25))
	curve.add_point(Vector2(1, 1))
	grow.curve = curve
	m.scale_curve = grow
	var fade := GradientTexture1D.new()
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.12, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0.38), Color(1, 1, 1, 0)])
	fade.gradient = g
	m.color_ramp = fade
	p.process_material = m
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 1.5
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = DUST_DAY
	mat.albedo_texture = _puff()
	quad.material = mat
	p.draw_pass_1 = quad
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


static func _puff() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.45), Color(1, 1, 1, 0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 64
	t.height = 64
	return t


func _set_dust(speed: float) -> void:
	var on := speed > DUST_MIN_SPEED and _dust_share > 0.0 and not (vehicle.owns_motion() and not vehicle.motor.grounded)
	var glow := vehicle.world.environment.get_night_glow() if on and vehicle.world.environment != null else _dust_glow
	if absf(glow - _dust_glow) > 0.02:
		_dust_glow = glow
		for p: GPUParticles3D in _dust:
			((p.draw_pass_1 as QuadMesh).material as StandardMaterial3D).albedo_color = DUST_DAY.lerp(DUST_NIGHT, glow)
	for i in _dust.size():
		if _dust[i].emitting != on:
			_dust[i].emitting = on
		if on:
			var w := wheels[wheels.size() - 2 + i]
			_dust[i].position = Vector3(w.x, 0.12, w.z + wheel_radius * 0.8)
			_dust[i].amount_ratio = clampf(speed / vehicle.tuning.fastest(), 0.15, 1.0) * _dust_share


func _update_dirt(delta: float, speed: float) -> void:
	var before := _dirt
	_dirt = clampf(_dirt + speed * delta * 0.0008, 0.35, 0.8)
	if floorf(before * 50.0) != floorf(_dirt * 50.0):
		for mi: MeshInstance3D in _meshes:
			mi.set_instance_shader_parameter(&"dust", _dirt)


func _update_light() -> void:
	var lit := vehicle.headlight
	if lit != _was_lit:
		_was_lit = lit
		Sfx.play_3d(self, SOUND_LIGHT, global_position)
		if lit and _light == null:
			_light = SpotLight3D.new()
			_light.light_color = Color(1.0, 0.95, 0.85)
			_light.light_energy = LIGHT_ENERGY
			_light.spot_range = LIGHT_RANGE
			_light.spot_angle = LIGHT_ANGLE
			_light.spot_attenuation = 0.6
			_light.distance_fade_enabled = true
			_light.distance_fade_begin = 70.0
			_light.position = lamp
			_light.rotation.x = -0.13
			_body.add_child(_light)
		if _light != null:
			_light.visible = lit
			_light.shadow_enabled = _local_shadows and vehicle.is_driven_here()
	var glow := 0.0 if vehicle.progress <= 0.0 else (1.0 if lit else (0.45 if vehicle.is_occupied() else 0.2))
	if glow != _glow:
		_glow = glow
		for mi: MeshInstance3D in _meshes:
			mi.set_instance_shader_parameter(&"glow", glow)


func _update_voice(delta: float, near: bool) -> void:
	var ridden := vehicle.get_driver() != ""
	if ridden != _was_ridden:
		_was_ridden = ridden
		if near:
			Sfx.play_3d(self, SOUND_START if ridden else SOUND_STOP, global_position)
	if vehicle.hull < _was_hull - 0.01 and near:
		Sfx.play_3d(self, SOUND_HIT, global_position)
	_was_hull = vehicle.hull
	if ridden and near and _hum == null:
		_hum = Sfx.play_3d(self, voice, global_position)
		if _hum != null:
			_hum_base_db = _hum.volume_db
	elif (not ridden or not near) and _hum != null:
		Sfx.stop(_hum)
		_hum = null
	if _hum != null:
		var share := clampf(vehicle.get_speed() / vehicle.tuning.top_speed, 0.0, 1.4)
		var pitch := lerpf(VOICE_IDLE, VOICE_FAST, share) + (VOICE_BOOST if vehicle.net_boost else 0.0)
		_hum.pitch_scale = lerpf(_hum.pitch_scale, pitch, 1.0 - exp(-6.0 * delta))
		_hum.volume_db = _hum_base_db + lerpf(VOICE_QUIET_DB, 0.0, clampf(share, 0.0, 1.0))


func _exit_tree() -> void:
	Sfx.stop(_hum)
	_hum = null
