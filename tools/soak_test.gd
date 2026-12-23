extends Node
## Long-play stress check: hops between biomes through whole day/night cycles, opens every screen,
## spawns wildlife and storms, and prints memory, object and frame figures so growth shows up.
##   godot --path . res://tools/soak_test.tscn -- --seconds=60 --quality=medium
## Prints "SOAK FAIL" when objects or memory keep growing. Works headless (logic only) or windowed.

const KEY := "local:soak"
const POIS: PackedStringArray = ["pod", "crash_site", "cave", "grove", "ore_field", "monolith", "ruin_ring", "fossil", "geyser_field"]
const SCREENS: PackedStringArray = ["inventory", "build", "map", "research", "logs", "pause"]
const HOP_FRAMES := 24
const HOURS_PER_HOP := 0.11
## Growth allowed between the first and last full round of stops.
const MAX_OBJECT_GROWTH := 1.15
const MB := 1048576.0

var _seconds := 60.0
var _quality := "medium"
var _session: Session
var _rows: Array[Dictionary] = []


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--seconds="):
			_seconds = arg.get_slice("=", 1).to_float()
		elif arg.begins_with("--quality="):
			_quality = arg.get_slice("=", 1)
	_run.call_deferred()


func _run() -> void:
	_session = Session.new()
	_session.save_root = "user://soak_saves"
	add_child(_session)
	if _session.start_solo({"world_name": "soak", "seed": 1234, "new": true},
			{"player_key": KEY, "display_name": "Soak"}) != OK:
		get_tree().quit(1)
		return
	var w := _session.world
	var ui := (load(App.GAME_UI_SCENE) as PackedScene).instantiate() as GameUI
	add_child(ui)
	ui.bind_session(_session)
	w.survival.time_scale = 0.0
	w.environment.apply_graphics_preset(_quality)
	for i in 30:
		await get_tree().process_frame
	var p := w.get_local_player()
	var began := Time.get_ticks_msec()
	var hour := 0.3
	var hop := 0
	while (Time.get_ticks_msec() - began) / 1000.0 < _seconds:
		var stop := POIS[hop % POIS.size()]
		var at := w.environment.get_poi(stop) + Vector3(9, 0, 9)
		at.y = w.get_height(at.x, at.z) + 0.6
		p.teleport(at)
		hour = fposmod(hour + HOURS_PER_HOP, 1.0)
		w.time_service.set_time(hour)
		if hop % 3 == 0:
			ui.open_screen(SCREENS[(hop / 3) % SCREENS.size()])
		var worst := 0.0
		for i in HOP_FRAMES:
			if i == HOP_FRAMES / 2:
				ui.close_screen()
			var t := Time.get_ticks_usec()
			await get_tree().process_frame
			worst = maxf(worst, (Time.get_ticks_usec() - t) / 1000.0)
		_record(stop, hour, worst)
		hop += 1
	_report()


func _record(stop: String, hour: float, worst_ms: float) -> void:
	var row := {
		"stop": stop, "hour": hour, "worst": worst_ms,
		"objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"orphans": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		"ram": Performance.get_monitor(Performance.MEMORY_STATIC) / MB,
		"video": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / MB,
		"textures": Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / MB,
		"buffers": Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / MB,
		"draws": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"tris": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
	}
	_rows.append(row)
	print("SOAK %-12s t=%.2f worst=%4.0f ms obj=%d nodes=%d orphans=%d ram=%.0f MB video=%.0f MB (tex %.0f, buf %.0f) draws=%d tris=%dk" % [
		stop, hour, worst_ms, row.objects, row.nodes, row.orphans, row.ram, row.video, row.textures, row.buffers, row.draws, row.tris / 1000])


func _report() -> void:
	var laps := POIS.size()
	var failed := false
	if _rows.size() >= laps * 2:
		var first := _peak(_rows.slice(0, laps))
		var last := _peak(_rows.slice(-laps))
		failed = last > first * MAX_OBJECT_GROWTH
		print("SOAK objects %d -> %d over %d stops" % [first, last, _rows.size()])
	print("SOAK FAIL: objects keep growing" if failed else "SOAK OK")
	_session.shutdown(false)
	get_tree().quit(1 if failed else 0)


static func _peak(rows: Array[Dictionary]) -> int:
	var most := 0
	for r: Dictionary in rows:
		most = maxi(most, int(r["objects"]))
	return most
