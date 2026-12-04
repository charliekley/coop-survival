class_name SignalArrayMachine
extends Machine
## Signal Array (the Act 1 finale): while powered it charges for params.charge_time seconds, then
## transmits once and for good. From then on every player on the server receives
## params.grants_log (the ending log; checked every params.grant_interval seconds so late joiners get
## it too). `progress` (0..1, replicated and saved) is the charge; 1 = transmitted.

const BEAM_HEIGHT := 120.0
const BEAM_RADIUS := 0.25
const BEAM_COLOR := Color(0.4, 1.0, 0.9)

var _grant_timer: float = 0.0
var _beam: MeshInstance3D


func is_transmitted() -> bool:
	return progress >= 1.0


func pre_tick(_delta: float) -> void:
	_wants_power = not is_transmitted()


func machine_tick(delta: float) -> void:
	if machine_def == null:
		return
	if is_transmitted():
		set_status("Signal sent")
		_grant_timer -= delta
		if _grant_timer <= 0.0:
			_grant_timer = float(machine_def.params.get("grant_interval", 1.0))
			_grant_to_everyone()
		return
	if not powered:
		set_status("No power (needs %d W)" % roundi(-machine_def.power))
		return
	var charge_time := maxf(0.01, float(machine_def.params.get("charge_time", 60.0)))
	progress = minf(1.0, progress + delta / charge_time)
	set_status("Charging %d%%" % roundi(progress * PERCENT))
	if is_transmitted():
		_grant_timer = 0.0


func _grant_to_everyone() -> void:
	var log_id := str(machine_def.params.get("grants_log", ""))
	if log_id == "" or world.story == null:
		return
	for p: Player in world.players.get_all_players():
		world.story.server_grant_log(p.player_key, log_id)


func _process(delta: float) -> void:
	super._process(delta)
	if is_transmitted() and _beam == null:
		_beam = MeshInstance3D.new()
		_beam.name = "Beam"
		var c := CylinderMesh.new()
		c.top_radius = BEAM_RADIUS
		c.bottom_radius = BEAM_RADIUS
		c.height = BEAM_HEIGHT
		c.radial_segments = 8
		_beam.mesh = c
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(BEAM_COLOR, 0.45)
		mat.disable_fog = true
		_beam.material_override = mat
		_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_beam.position = Vector3(0, BEAM_HEIGHT * 0.5 + 3.0, 0)
		add_child(_beam)
