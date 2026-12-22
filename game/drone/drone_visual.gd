class_name DroneVisual
extends Node3D
## What a Petrel looks and sounds like: one body, four fans, a lamp made when it is first needed (never a
## shadow) and a quiet fan loop. Cosmetic only; hidden for the pilot, whose eye is in its nose.

const MODEL := "res://assets/models/drone/petrel.glb"
## Fan pivots, as in tools/blender/drone.py (Godot x, y, z = Blender x, z, -y).
const FANS: Array[Vector3] = [Vector3(-0.225, 0.135, -0.13), Vector3(0.225, 0.135, -0.13), Vector3(-0.2, 0.135, 0.16), Vector3(0.2, 0.135, 0.16)]
const FAN_SPEED := 46.0
const SPIN_RATE := 2.5
## Lean into the motion: radians per m/s, and the most of it.
const LEAN := 0.022
const LEAN_MAX := 0.32
const LEAN_RATE := 6.0
const BODY_RANGE := 110.0
const FAN_RANGE := 35.0
const ANIMATE_RANGE := 60.0
const LAMP_ENERGY := 9.0
const LAMP_RANGE := 34.0
const LAMP_ANGLE := 34.0
const LAMP_AT := Vector3(0.0, 0.12, -0.34)
const LAMP_FADE := 60.0
const VOICE := "drone_fans"
const PILOT_DB := -7.0
const PITCH_SLOW := 0.88
const PITCH_FAST := 1.12
const DUST := 0.06

var drone: Drone
var _body: Node3D
var _fans: Array[MeshInstance3D] = []
var _spin: float = 0.0
var _angle: float = 0.0
var _lamp: SpotLight3D
var _voice: AudioStreamPlayer3D
var _voice_db: float = 0.0
var _was_state: int = -1
var _glow: float = -1.0
var _meshes: Array[MeshInstance3D] = []


func setup(p_drone: Drone) -> void:
	drone = p_drone
	name = "Visual"
	_body = Node3D.new()
	_body.name = "Lean"
	add_child(_body)
	var parts := PropModel.load_meshes(MODEL)
	_add(parts.get("Body"), Vector3.ZERO, BODY_RANGE)
	for at: Vector3 in FANS:
		var fan := _add(parts.get("Fan"), at, FAN_RANGE)
		if fan != null:
			fan.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_fans.append(fan)


func _add(mesh: Variant, at: Vector3, reach: float) -> MeshInstance3D:
	if not mesh is Mesh:
		return null
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = VehicleVisual.material()
	mi.position = at
	mi.visibility_range_end = reach
	mi.set_instance_shader_parameter(&"dust", DUST)
	_body.add_child(mi)
	_meshes.append(mi)
	return mi


func _ready() -> void:
	top_level = true


func _process(delta: float) -> void:
	if drone == null or drone.motor == null:
		return
	var mine := drone.is_flown_here()
	_body.visible = not mine
	global_transform = drone.view_transform() if mine else drone.get_drawn_transform()
	var camera := get_viewport().get_camera_3d()
	var near := camera != null and camera.global_position.distance_squared_to(global_position) < ANIMATE_RANGE * ANIMATE_RANGE
	_update_state(near)
	_update_lamp(mine)
	if not near:
		return
	var turning := drone.in_air() and drone.state != Drone.State.FALLING
	_spin = lerpf(_spin, 1.0 if turning else 0.0, 1.0 - exp(-SPIN_RATE * delta))
	if _voice != null:
		var share := clampf(drone.get_velocity().length() / drone.world.power.drones.config.boost_speed, 0.0, 1.0)
		_voice.pitch_scale = lerpf(_voice.pitch_scale, lerpf(PITCH_SLOW, PITCH_FAST, share), 1.0 - exp(-4.0 * delta))
		_voice.volume_db = _voice_db + (PILOT_DB if mine else 0.0) + linear_to_db(maxf(_spin, 0.05))
	if mine:
		return
	if _spin > 0.01:
		_angle = wrapf(_angle + _spin * FAN_SPEED * delta, -PI, PI)
		for i in _fans.size():
			_fans[i].rotation.y = _angle if i % 2 == 0 else -_angle
	var v := global_basis.inverse() * drone.get_velocity() if turning else Vector3.ZERO
	var t := 1.0 - exp(-LEAN_RATE * delta)
	_body.rotation.x = lerpf(_body.rotation.x, clampf(v.z * LEAN, -LEAN_MAX, LEAN_MAX), t)
	_body.rotation.z = lerpf(_body.rotation.z, clampf(-v.x * LEAN, -LEAN_MAX, LEAN_MAX), t)


func _update_state(near: bool) -> void:
	var humming := near and drone.in_air() and drone.state != Drone.State.FALLING
	if humming and _voice == null:
		_voice = Sfx.play_3d(self, VOICE, global_position)
		if _voice != null:
			_voice_db = _voice.volume_db
	elif not humming and _voice != null:
		Sfx.stop(_voice)
		_voice = null
	if drone.state != _was_state:
		if drone.state == Drone.State.PILOTED:
			Sfx.play_3d(self, "drone_launch", global_position)
		elif drone.state == Drone.State.GROUNDED and _was_state >= 0:
			Sfx.play_3d(self, "vehicle_hit" if _was_state == Drone.State.FALLING else "drone_land", global_position)
		_was_state = drone.state


func _update_lamp(mine: bool) -> void:
	if drone.lamp and _lamp == null:
		_lamp = SpotLight3D.new()
		_lamp.light_color = Color(1.0, 0.95, 0.85)
		_lamp.light_energy = LAMP_ENERGY
		_lamp.spot_range = LAMP_RANGE
		_lamp.spot_angle = LAMP_ANGLE
		_lamp.spot_attenuation = 0.7
		_lamp.distance_fade_enabled = true
		_lamp.distance_fade_begin = LAMP_FADE
		add_child(_lamp)
	if _lamp != null:
		_lamp.visible = drone.lamp
		# It looks where the pilot looks.
		_lamp.position = Vector3.ZERO if mine else LAMP_AT
		_lamp.rotation.x = 0.0 if mine else drone.net_pitch
	var glow := 1.0 if drone.lamp else (0.5 if drone.in_air() else 0.18)
	if glow != _glow:
		_glow = glow
		for m: MeshInstance3D in _meshes:
			m.set_instance_shader_parameter(&"glow", glow)


func _exit_tree() -> void:
	Sfx.stop(_voice)
	_voice = null
