class_name HorizonGiant
extends Node3D
## The Cradleback: once in a few days something the size of a hill walks past beyond the rim, at dusk, at
## dawn or in heavy local weather. Child "Horizon" of CreatureService on every peer.
##
## The host owns the schedule and replicates only the pass (GiantPass); the position follows from the world
## clock. It has no body, no health and no way into the playable square. What it does do: the ground shakes
## under its steps, it calls, animals stop to listen, and a scanner can read it from anywhere on the map.
## Each peer hears its steps and calls when sound would have travelled that far.

const CONFIG_PATH: String = "res://game/creatures/horizon_giant_config.tres"
const MODEL_PATH: String = "res://assets/models/creatures/cradleback.glb"
const SHADER_PATH: String = "res://game/creatures/shaders/cradleback.gdshader"
const SCANNABLE_ID: String = "bio_cradleback"
const INSTANCE_KEY: String = "wild:giant"
const STEP_SOUND: String = "giant_step"
const CALL_SOUND: String = "giant_call"
## World and structures hide it from the scanner.
const SIGHT_MASK: int = 1 | 4
## Linear sunlight on its hide at the horizon and at noon.
const SUN_LOW := Vector3(1.0, 0.26, 0.11)
const SUN_HIGH := Vector3(1.0, 0.83, 0.6)
const CULL_MARGIN: float = 60.0
const POINTS: PackedStringArray = ["south", "south-east", "east", "north-east", "north", "north-west", "west", "south-west"]
## Most sounds caught up in one frame after a hitch or a clock jump.
const MAX_LAG_EVENTS: int = 1

## Local: the local player's scanner now points at it (or no longer does).
signal aim_changed(aimed: bool)
## Everyone: a pass began.
signal pass_started(close: bool)
## Everyone: it is gone again.
signal pass_ended

@export var config: HorizonGiantConfig

var world: World
var service: CreatureService
## Null while it is nowhere near.
var walk: GiantPass
## Server: passes completed, and the world second the next one may start.
var sightings: int = 0
var next_at: float = -1.0
var aimed: bool = false
var _rng := RandomNumberGenerator.new()
var _check_in: float = 0.0
var _look_in: float = 0.0
var _host_calls: int = 0
var _host_steps: int = 0
var _heard_calls: int = 0
var _heard_steps: int = 0
var _tremor: float = 0.0
var _tremor_t: float = 0.0
var _shaken: Camera3D
var _mesh: MeshInstance3D
var _mat: ShaderMaterial
var _subject: Scannable


func setup(p_service: CreatureService) -> void:
	service = p_service
	world = p_service.world
	if config == null:
		config = load(CONFIG_PATH) as HorizonGiantConfig
	if config == null:
		config = HorizonGiantConfig.new()
	_rng.randomize()


func _ready() -> void:
	_subject = Scannable.new()
	_subject.name = "Subject"
	_subject.scannable_id = SCANNABLE_ID
	_subject.instance_key = INSTANCE_KEY
	add_child(_subject)
	visible = false


# --- Shared state ------------------------------------------------------------------------------------

func _clock() -> float:
	return world.time_service.get_world_seconds() if world != null and world.time_service != null else 0.0


func _half() -> float:
	return world.environment.get_world_size() * 0.5


func is_active() -> bool:
	return walk != null


func elapsed() -> float:
	return _clock() - walk.start if walk != null else -1.0


## 0..1 how far it has come out of the haze.
func presence() -> float:
	return walk.presence(config, elapsed()) if walk != null else 0.0


func ground_position() -> Vector3:
	return walk.position(config, _half(), elapsed()) if walk != null else Vector3.INF


func body_position() -> Vector3:
	return ground_position() + Vector3.UP * config.body_height


## "Heavy footfalls to the north-east" for the weather station ("" when there is nothing to feel).
func report_from(at: Vector3) -> String:
	if walk == null or presence() <= 0.0:
		return ""
	var d := ground_position() - at
	return "Heavy footfalls to the " + compass_point(d)


## North is -Z, like the compass strip.
static func compass_point(d: Vector3) -> String:
	return POINTS[posmod(roundi(atan2(d.x, d.z) / (TAU / 8.0)), 8)]


# --- Server: schedule --------------------------------------------------------------------------------

func _server_advance(delta: float) -> void:
	if walk != null:
		_server_wildlife()
	_check_in -= delta
	if _check_in > 0.0:
		return
	_check_in = config.check_interval_s
	var now := _clock()
	var day := world.time_service.config.day_length_s
	if next_at < 0.0:
		next_at = config.first_after_days * day
	if walk != null:
		var t := now - walk.start
		if t >= 0.0 and t < config.duration(walk.close):
			return
		# A sleep or a clock jump can swallow a pass: then it does not count and comes again soon.
		var seen := t >= 0.0 and t < config.duration(walk.close) + config.check_interval_s * 5.0
		if seen:
			sightings += 1
		next_at = now + (_rng.randf_range(config.gap_days.x, config.gap_days.y) if seen else config.retry_days) * day
		_set_pass(null)
		return
	if now >= next_at and window_open(world.time_service.get_time_of_day()):
		server_begin((sightings + 1) % maxi(config.close_every, 1) == 0)


func window_open(time_of_day: float) -> bool:
	for window: Vector2 in [config.dawn, config.dusk]:
		if time_of_day >= window.x and time_of_day <= window.y:
			return true
	if sightings == 0 or world.time_service.weather == null or world.time_service.is_night():
		return false
	for p: Player in world.players.get_all_players():
		var local := world.time_service.weather.amounts_at(p.global_position)
		if local[local.max_axis_index()] >= config.weather_amount:
			return true
	return false


## Server: start a pass now (the schedule, tests, debug).
func server_begin(close: bool, bearing: float = INF, side: int = 0) -> void:
	if world == null or not world.is_server() or world.environment == null:
		return
	if not is_finite(bearing):
		bearing = _pick_bearing(close)
	if side == 0:
		side = 1 if _rng.randf() < 0.5 else -1
	_set_pass(GiantPass.create(_clock(), close, bearing, side))


## Near the sun, for the silhouette; a close pass comes by on the side where people are.
func _pick_bearing(close: bool) -> float:
	if close:
		var middle := Vector3.ZERO
		var players := world.players.get_all_players()
		for p: Player in players:
			middle += p.global_position / float(players.size())
		if Vector2(middle.x, middle.z).length() >= config.side_min_distance:
			return atan2(middle.x, middle.z)
	var sun := world.environment.get_sun_direction()
	return wrapf(atan2(sun.x, sun.z) + _rng.randf_range(-config.bearing_spread, config.bearing_spread), -PI, PI)


func _set_pass(next: GiantPass) -> void:
	_apply_pass(next)
	_rpc_pass.rpc(next.to_dict() if next != null else {})


func send_snapshot(peer_id: int) -> void:
	if walk != null:
		_rpc_pass.rpc_id(peer_id, walk.to_dict())


@rpc("authority", "call_remote", "reliable")
func _rpc_pass(data: Dictionary) -> void:
	_apply_pass(GiantPass.from_dict(data))


func _apply_pass(next: GiantPass) -> void:
	var had := walk != null
	walk = next
	# Joining or loading mid-pass: what already sounded stays quiet.
	var t := elapsed()
	_host_calls = GiantPass.calls(config, t) if next != null else 0
	_host_steps = GiantPass.steps(config, t) if next != null else 0
	_heard_calls = _host_calls
	_heard_steps = _host_steps
	_look_in = 0.0
	if next != null:
		pass_started.emit(next.close)
	elif had:
		_leave()
		pass_ended.emit()


## Calls quiet every animal; a foot coming down only those near the rim it passes.
func _server_wildlife() -> void:
	var t := elapsed()
	if presence() <= 0.0:
		return
	var n := GiantPass.calls(config, t)
	var s := GiantPass.steps(config, t)
	var called := n > _host_calls
	var stepped := s > _host_steps
	_host_calls = n
	_host_steps = s
	if not called and not stepped:
		return
	var at := ground_position()
	for node: Node3D in service.get_creature_nodes():
		var c := node as Creature
		if called:
			c.hush(at, config.hush_call_s)
		elif CreatureAI.flat_dist(c.position, at) <= config.hush_step_range:
			c.hush(at, config.hush_step_s)


func serialize() -> Dictionary:
	var out := {"sightings": sightings, "next_at": next_at}
	if walk != null:
		out["pass"] = walk.to_dict()
	return out


func deserialize(data: Variant) -> void:
	if not data is Dictionary:
		return
	var d: Dictionary = data
	sightings = maxi(0, int(d.get("sightings", 0)))
	next_at = float(d.get("next_at", -1.0))
	if not is_finite(next_at):
		next_at = -1.0
	walk = GiantPass.from_dict(d.get("pass"))


# --- Scanning ----------------------------------------------------------------------------------------

## Server and client: what UnlockService needs to check a scan of it ({} = not there).
func scan_target() -> Dictionary:
	if walk == null or presence() < config.scan_presence:
		return {}
	return {"id": SCANNABLE_ID, "pos": body_position(), "timed": true, "reach": config.scan_reach}


## Local: the scan subject if `player` looks straight at it with nothing in between, else null.
func subject_for(player: Player) -> Scannable:
	if player == null or walk == null or presence() < config.scan_presence:
		return null
	var from := player.get_aim_origin()
	var dir := player.get_aim_direction()
	if not looks_at(from, dir):
		return null
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * config.sight_ray_m, SIGHT_MASK, [player.get_rid()])
	return _subject if player.get_world_3d().direct_space_state.intersect_ray(q).is_empty() else null


## Does the ray pass through the body's ellipsoid?
func looks_at(from: Vector3, dir: Vector3) -> bool:
	if walk == null:
		return false
	var h := walk.heading()
	var into := Basis(h.cross(Vector3.UP), Vector3.UP, h).transposed()
	var e := config.aim_extents
	var o := into * (from - body_position()) / e
	var d := into * dir / e
	var t := -o.dot(d) / maxf(d.length_squared(), 0.0000001)
	return t > 0.0 and (o + d * t).length_squared() <= 1.0


# --- Every peer: look, sound and tremor --------------------------------------------------------------

func _process(delta: float) -> void:
	if world == null or world.time_service == null or world.environment == null or not world.is_configured():
		return
	if world.is_server() and service.ai_enabled:
		_server_advance(delta)
	if walk == null or not world.wants_visuals():
		return
	var t := elapsed()
	var there := presence()
	if visible != (there > 0.0):
		visible = there > 0.0
	if not visible:
		return
	if _mesh == null:
		_build()
	var at := ground_position()
	var h := walk.heading()
	global_transform = Transform3D(Basis.looking_at(h).scaled(Vector3.ONE * config.scale), at)
	_mat.set_shader_parameter("walk", t / config.gait_s)
	_mat.set_shader_parameter("presence", there)
	_look_in -= delta
	if _look_in <= 0.0:
		_look_in = config.look_interval_s
		_update_look(there)
	_update_sound(t, at)
	_shake(delta)


## A small copy of its look for ShaderWarmup, so the first pass neither loads nor compiles during play.
func sample_body() -> MeshInstance3D:
	if _mesh == null:
		_build()
	var copy := MeshInstance3D.new()
	copy.mesh = _mesh.mesh
	copy.material_override = _mat
	copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return copy


func _build() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = load(SHADER_PATH) as Shader
	_mat.set_shader_parameter("stride", config.stride)
	_mesh = MeshInstance3D.new()
	_mesh.name = "Body"
	var scene := load(MODEL_PATH) as PackedScene
	if scene != null:
		var model := scene.instantiate()
		var found := model.find_children("*", "MeshInstance3D", true, false)
		if not found.is_empty():
			_mesh.mesh = (found[0] as MeshInstance3D).mesh
		model.free()
	_mesh.material_override = _mat
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_mesh.extra_cull_margin = CULL_MARGIN
	add_child(_mesh)


func _update_look(there: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var at := cam.global_position if cam != null else Vector3.ZERO
	var env := world.environment
	var sun := env.get_sun_direction()
	var day := smoothstep(-0.12, 0.25, sun.y)
	_mat.set_shader_parameter("haze", env.get_horizon_color(walk.outward()))
	# Dust and thick local weather around the viewer leave only a shadow of it.
	var local := world.time_service.weather.amounts_at(at)
	var murk := maxf(env.storm_amount, local[local.max_axis_index()])
	_mat.set_shader_parameter("haze_share", lerpf(config.pick(config.haze, walk.close), config.murk_haze, murk))
	_mat.set_shader_parameter("light_up", lerpf(0.12, 1.0, day))
	_mat.set_shader_parameter("sun_dir", sun)
	_mat.set_shader_parameter("sun_tint", SUN_LOW.lerp(SUN_HIGH, day))
	_mat.set_shader_parameter("glow", lerpf(0.95, 0.12, day) * (0.55 + 0.45 * env.pulse_strength_at(Vector3.ZERO)))
	var music := env.get_music()
	if music != null:
		music.set_awe(there)
	var player := world.get_local_player()
	_set_aimed(player != null and _holds_scanner(player) and subject_for(player) != null)


static func _holds_scanner(player: Player) -> bool:
	var def := Content.get_item(player.held_item_id)
	return def != null and def.tool_kind == UnlockService.SCANNER_TOOL_KIND


func _set_aimed(value: bool) -> void:
	if value != aimed:
		aimed = value
		aim_changed.emit(value)


## Steps and calls arrive as late as the distance makes them.
func _update_sound(t: float, at: Vector3) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var distance := cam.global_position.distance_to(at)
	var heard := t - distance / config.sound_speed
	var n := GiantPass.calls(config, heard)
	if n > _heard_calls:
		if n - _heard_calls <= MAX_LAG_EVENTS:
			Sfx.play_3d(self, CALL_SOUND, at + Vector3.UP * config.body_height)
		_heard_calls = n
	var s := GiantPass.steps(config, heard)
	if s > _heard_steps:
		if s - _heard_steps <= MAX_LAG_EVENTS:
			Sfx.play_3d(self, STEP_SOUND, at)
			var near := clampf(1.0 - distance / config.tremor_range, 0.0, 1.0)
			_tremor = config.tremor_angle * near * near
			_tremor_t = 0.0
			_shaken = cam
		_heard_steps = s


## A short, fading roll of the camera. Off with the camera motion setting.
func _shake(delta: float) -> void:
	if _tremor <= 0.0:
		return
	_tremor_t += delta
	if not is_instance_valid(_shaken):
		_tremor = 0.0
		return
	var left := 1.0 - _tremor_t / config.tremor_s
	if left <= 0.0 or not bool(Settings.get_value("camera_motion", true)):
		_still()
		return
	var a := _tremor * left * left
	var f := _tremor_t * TAU * config.tremor_hz
	_shaken.rotation = Vector3(sin(f) * a, 0.0, sin(f * 0.73 + 0.8) * a)


func _still() -> void:
	_tremor = 0.0
	if is_instance_valid(_shaken):
		_shaken.rotation = Vector3.ZERO
	_shaken = null


func _leave() -> void:
	visible = false
	_still()
	_set_aimed(false)
	if world != null and world.environment != null and world.environment.get_music() != null:
		world.environment.get_music().set_awe(0.0)


func _exit_tree() -> void:
	_still()
