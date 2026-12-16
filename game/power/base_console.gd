class_name BaseConsole
extends StationGeometry

signal received(snapshot: Dictionary)
static var _frame: ArrayMesh


func _on_interacted(_player: Player) -> void:
	world.request_ui("base_console", {"terminal": entity_id})


func machine_tick(_delta: float) -> void:
	set_status("Local diagnostics")


func server_configure(key: String, request: Dictionary) -> String:
	if not is_server() or world.survival.is_dead(key):
		return "Terminal unavailable"
	var peer := world.power.peer_for_key(key)
	if peer <= 0:
		return "Unknown operator"
	var changed_count := -1
	match request.get("action"):
		"survey":
			pass
		"paint":
			var code: Variant = request.get("code")
			if not code is String or not StructurePiece.valid_finish(code):
				return "Invalid finish"
			changed_count = world.building.server_paint(key, global_position, code)
		_:
			return "Unknown operation"
	var snapshot := survey(key)
	snapshot["painted"] = changed_count
	_report.rpc_id(peer, snapshot)
	return ""


@rpc("authority", "call_local", "reliable")
func _report(snapshot: Dictionary) -> void:
	received.emit(snapshot)


func survey(key: String) -> Dictionary:
	var info := world.power.get_network_stats(self)
	var jobs := []
	var closest := INF
	info["weather"] = ""
	for m: Machine in world.power.get_network_machines(self):
		if m is BaseConsole or m is StorageMachine:
			continue
		if m is WeatherStation and m.powered:
			var distance := m.global_position.distance_squared_to(global_position)
			if distance < closest:
				info.weather = m.status_text
				closest = distance
		if m.demand_now > 0 and m.powered:
			info.satisfied = true
		jobs.append([m.machine_def.display_name, m.status_text, m.output_now - m.demand_now, m.progress])
	var counts := {}
	var occupied := 0
	var capacity := 0
	var crates := 0
	for m: Machine in world.power.get_machines():
		if not m is StorageMachine or m.global_position.distance_to(global_position) > BuildService.FINISH_RADIUS:
			continue
		if world.building.get_piece_owner(m.entity_id) == world.building.config.pod_owner:
			continue
		var inv := world.inventory.get_inventory(m.get_input_inventory_id())
		if inv == null:
			continue
		crates += 1
		capacity += inv.size()
		for i in inv.size():
			if not inv.is_slot_empty(i):
				occupied += 1
		var items := inv.to_counts()
		for id: String in items:
			counts[id] = int(counts.get(id, 0)) + int(items[id])
	info.merge({"jobs":jobs, "stock":counts, "crates":crates, "occupied":occupied, "capacity":capacity,
		"air":world.is_breathable(global_position + Vector3.UP),
		"roof":world.is_sheltered(global_position + Vector3.UP),
		"storm":world.environment.storm_amount,
		"pieces":world.building.finish_targets(key, global_position).size()})
	return info


func _ready() -> void:
	super._ready()
	if DisplayServer.get_name() == "headless":
		return
	if _frame == null:
		_begin()
		_bar(Vector3(0,.06,0),Vector3(1.12,.12,.81),FRAME)
		_bar(Vector3(0,.15,0),Vector3(.88,.07,.69),STEEL)
		_bar(Vector3(0,.64,0),Vector3(.62,1,.43),FRAME)
		_bar(Vector3(0,.62,.22),Vector3(.41,.74,.04),STEEL)
		for i in 7:
			_bar(Vector3(0,.36+.055*i,.25),Vector3(.31,.025,.036),FRAME)
		_bar(Vector3(0,1.41,0),Vector3(1.36,.82,.34),FRAME)
		_bar(Vector3(0,1.43,.18),Vector3(1.18,.61,.04),STEEL)
		_bar(Vector3(0,1.43,.205),Vector3(1.14,.56,.02),Color("061d2b"))
		_bar(Vector3(0,1.05,.22),Vector3(1.34,.12,.57),PORCELAIN)
		_bar(Vector3(0,1.116,.365),Vector3(1.07,.02,.216),FRAME)
		for side: int in [-1,1]:
			_bar(Vector3(.665*side,1.44,0),Vector3(.128,.79,.419),PORCELAIN)
			_bar(Vector3(.665*side,1.58,0),Vector3(.134,.077,.427),SIGNAL)
			_bar(Vector3(.32*side,.58,0),Vector3(.09,.81,.48),PORCELAIN)
			_bar(Vector3(.41*side,.126,.403),Vector3(.18,.024,.015),MINT)
		for i in 12:
			var h := .08+.19*absf(sin(i*.41))
			_bar(Vector3(-.489+i*.049,1.23+h*.5,.222),Vector3(.032,h,.01),MINT if i<9 else LENS)
			for j in 3:
				_bar(Vector3(-.464+i*.084,1.135,.302+j*.063),Vector3(.071,.022,.05),SIGNAL if i>9 else STEEL)
		for i in 5:
			_bar(Vector3(.153,1.28+i*.075,.222),Vector3(.029,.03,.01),MINT if i!=2 else SIGNAL)
			_bar(Vector3(.351,1.28+i*.075,.222),Vector3(.295,.018,.01),STEEL)
		_bar(Vector3(-.22,1.61,.222),Vector3(.558,.021,.01),LENS)
		_frame = _end()
	var housing := MeshInstance3D.new()
	housing.mesh = _frame
	add_child(housing)


static func clear_cache() -> void:
	_frame = null
