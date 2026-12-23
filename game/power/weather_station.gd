class_name WeatherStation
extends StationGeometry
## A powered mast samples unfiltered air at the installation site.
static var _body: ArrayMesh
static var _cups: ArrayMesh
var _rotor: MeshInstance3D
var _sample_in := 0.0


func pre_tick(_delta: float) -> void:
	_wants_power = true


static func forecast(storm: StormCycle) -> String:
	if not storm.config.storms_enabled and storm.phase == StormCycle.Phase.CLEAR:
		return "Stable skies"
	var seconds := storm.time_left
	if storm.phase == StormCycle.Phase.CLEAR:
		seconds += storm.config.storm_warning_s
	var n := ceili(seconds)
	var event := "Clearing" if storm.is_storm() else "Dust storm"
	return "%s in %d:%02d" % [event,floori(n/60.0),n%60]


func machine_tick(delta: float) -> void:
	if not powered:
		set_status("Requires 3 W")
		_sample_in = 0
		return
	_sample_in -= delta
	if _sample_in > 0:
		return
	_sample_in = .5
	var hazards := world.survival.get_hazards_at(global_position+Vector3.UP,false)
	var air := "Clear air" if hazards.is_empty() else ", ".join(hazards).replace("_"," ").capitalize()
	if world.time_service.storm.is_storm():
		air = "Dust" if hazards.is_empty() else "Dust + "+air
	var steps := world.creatures.giant.report_from(global_position) if world.creatures != null else ""
	if steps != "":
		air = steps
	set_status("%s   /   %s   /   %s" % [forecast(world.time_service.storm),
		world.time_service.weather.forecast_at(global_position), air])


func _ready() -> void:
	super._ready()
	if DisplayServer.get_name()=="headless":
		return
	if _body == null:
		_begin()
		_drum(.085,.55,.17,FRAME,.85)
		_drum(.23,.41,.16,PORCELAIN,.56)
		_drum(1.36,.074,2.19,STEEL)
		_drum(.63,.21,.68,FRAME)
		for i in 6:
			_drum(1.62+i*.073,.245,.048,PORCELAIN,.78)
		for y: float in [.35,.94,1.51,2.1]:
			_drum(y,.219,.074,SIGNAL)
		_bar(Vector3(0,.65,.21),Vector3(.32,.41,.135),PORCELAIN)
		_bar(Vector3(0,.7,.283),Vector3(.24,.19,.016),FRAME)
		for i in 3:
			_bar(Vector3(0,.66+i*.045,.294),Vector3(.144,.014,.009),MINT)
		_body = _end()
		_begin()
		_drum(0,.12,.22,SIGNAL,.6)
		for i in 3:
			var theta := i*TAU/3
			_bar(Vector3(.226,0,0),Vector3(.46,.04,.04),STEEL,theta)
			var cup := SphereMesh.new()
			cup.radius = .144
			cup.height = .144
			cup.radial_segments = 12
			cup.rings = 5
			cup.is_hemisphere = true
			var b := Basis(Vector3.UP,theta)
			_part(cup,b*Vector3(.42,0,0),PORCELAIN,b*Basis(Vector3.RIGHT,PI*.5))
		_cups = _end()
	var tower := MeshInstance3D.new()
	tower.mesh = _body
	add_child(tower)
	_rotor = MeshInstance3D.new()
	_rotor.mesh = _cups
	_rotor.position.y = 2.48
	add_child(_rotor)
	set_process(true)


func _process(delta: float) -> void:
	if world != null:
		var dt := visual_step(delta)
		if dt > 0:
			_rotor.rotate_y(dt*(1.8+world.environment.storm_amount*4.5))


static func clear_cache() -> void:
	_body = null
	_cups = null
