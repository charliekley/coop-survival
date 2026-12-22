class_name HeartbeatFx
extends Node3D
## Local (client-only) senses of the planet's heartbeat: a deep thump and a breath of lifted dust when
## the wave reaches the listener, and a hum near the black-stone landmarks that swells as it passes.
## The glow itself lives in the shaders (EnvMaterials); timing comes from GameEnvironment's world clock.

## Dust mote look (the amount, radius, rise and lifetime are HeartbeatConfig data).
const DUST_MOTE_SIZE: float = 0.05
const DUST_SPREAD_DEG: float = 25.0
const DUST_EXPLOSIVENESS: float = 0.7
const DUST_DAMPING: Vector2 = Vector2(0.3, 0.6)
const DUST_SCALE: Vector2 = Vector2(0.5, 1.0)
## Fraction of the rise speed pulling the motes back down.
const DUST_SETTLE: float = 0.3
const DUST_FADE: PackedFloat32Array = [0.0, 0.3, 1.0]
const DUST_AABB_HEIGHT: float = 4.0

var _env: GameEnvironment
var _cfg: HeartbeatConfig
var _thump: AudioStreamPlayer
var _dust: GPUParticles3D
## [AudioStreamPlayer3D, base volume_db]
var _hums: Array[Array] = []
var _was_above: bool = false
var _particle_density: float = 1.0


func setup(env: GameEnvironment, cfg: HeartbeatConfig) -> void:
	_env = env
	_cfg = cfg
	_clear()
	if not Sfx.is_available() or cfg == null:
		set_process(false)
		return
	var lib := Sfx.get_library()
	var thump := lib.find(cfg.thump_sound_id)
	if thump != null and thump.stream != null:
		_thump = AudioStreamPlayer.new()
		_thump.name = "Thump"
		_thump.stream = thump.stream
		_thump.bus = thump.bus
		_thump.volume_db = thump.volume_db
		add_child(_thump)
	var hum := lib.find(cfg.hum_sound_id)
	if hum != null and hum.stream != null:
		for id: String in cfg.hum_landmarks:
			if not env.get_landmarks().has(id):
				continue
			var p := AudioStreamPlayer3D.new()
			p.name = "Hum_" + id
			p.stream = Sfx.make_looping(hum.stream)
			p.bus = hum.bus
			p.volume_db = hum.volume_db
			p.max_distance = cfg.hum_max_distance
			p.unit_size = cfg.hum_unit_size
			add_child(p)
			p.global_position = env.get_poi(id) + Vector3.UP * env.get_landmark_spec(id).light_height
			p.play()
			_hums.append([p, hum.volume_db])
	if cfg.dust_amount > 0:
		_dust = _make_dust()
		add_child(_dust)
	set_process(true)


func set_particle_density(density: float) -> void:
	_particle_density = density
	if _dust != null:
		_dust.amount_ratio = density
		_dust.visible = density > 0.0


func _process(_delta: float) -> void:
	if _env == null:
		return
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		var s := _env.pulse_strength_at(cam.global_position)
		var above := s >= _cfg.thump_threshold
		if above and not _was_above:
			_on_wave_arrived(cam.global_position)
		_was_above = above
	for pair: Array in _hums:
		var p := pair[0] as AudioStreamPlayer3D
		if p.stream_paused != _env.heart_silent:
			p.stream_paused = _env.heart_silent
		p.volume_db = float(pair[1]) + _cfg.hum_pulse_db * _env.pulse_strength_at(p.global_position)


func _on_wave_arrived(at: Vector3) -> void:
	if _thump != null:
		_thump.play()
	if _dust != null and _particle_density > 0.0:
		_dust.global_position = Vector3(at.x, _env.get_height(at.x, at.z), at.z)
		_dust.restart()


func _exit_tree() -> void:
	_clear()


## Stops the loops before the AudioServer shuts down (else their playbacks are reported as leaked).
func _clear() -> void:
	for pair: Array in _hums:
		var p := pair[0] as AudioStreamPlayer3D
		if is_instance_valid(p):
			p.stop()
			p.stream = null
			p.queue_free()
	_hums.clear()
	if _thump != null and is_instance_valid(_thump):
		_thump.stop()
		_thump.stream = null
		_thump.queue_free()
	_thump = null
	if _dust != null and is_instance_valid(_dust):
		_dust.queue_free()
	_dust = null


## Fine motes that lift off the ground around the listener and settle again.
func _make_dust() -> GPUParticles3D:
	var c := _cfg.dust_color
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color(c, 0.0), c, Color(c, 0.0)])
	ramp.offsets = DUST_FADE
	var ramp_tex := GradientTexture1D.new()
	ramp_tex.gradient = ramp
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(_cfg.dust_radius, 0.1, _cfg.dust_radius)
	pm.direction = Vector3.UP
	pm.spread = DUST_SPREAD_DEG
	pm.initial_velocity_min = _cfg.dust_rise * 0.5
	pm.initial_velocity_max = _cfg.dust_rise
	pm.gravity = Vector3(0.0, -_cfg.dust_rise * DUST_SETTLE, 0.0)
	pm.damping_min = DUST_DAMPING.x
	pm.damping_max = DUST_DAMPING.y
	pm.scale_min = DUST_SCALE.x
	pm.scale_max = DUST_SCALE.y
	pm.color_ramp = ramp_tex
	var qm := StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.vertex_color_use_as_albedo = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * DUST_MOTE_SIZE
	quad.material = qm
	var p := GPUParticles3D.new()
	p.name = "Dust"
	p.amount = _cfg.dust_amount
	p.lifetime = _cfg.dust_lifetime
	p.one_shot = true
	p.explosiveness = DUST_EXPLOSIVENESS
	p.emitting = false
	p.process_material = pm
	p.draw_pass_1 = quad
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-_cfg.dust_radius, -1.0, -_cfg.dust_radius), Vector3(_cfg.dust_radius * 2.0, DUST_AABB_HEIGHT, _cfg.dust_radius * 2.0))
	p.amount_ratio = _particle_density
	return p
