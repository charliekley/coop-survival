extends Node
## Renders day/night screenshots of the biome into docs/screenshots/.
## Needs a real or virtual display + Vulkan (e.g. Xvfb + Mesa lavapipe):
##   xvfb-run -a -s "-screen 0 1600x900x24" godot --path . res://tools/capture_screenshots.tscn -- --seed=1234
## (Run as a scene, not with -s, so autoloads such as Content are available.)
## Options: --out=res://docs/screenshots  --seed=N  --size=1600x900

const VIEWS: Array[Dictionary] = [
	{"name": "crash_site", "poi": "crash_site", "offset": Vector3(-14, 4, 18), "look_poi": "crash_site", "look_offset": Vector3(0, 2, 0)},
	{"name": "pod", "poi": "pod", "offset": Vector3(6, 2.5, 7), "look_poi": "pod", "look_offset": Vector3(0, 1, 0)},
	{"name": "grove", "poi": "grove", "offset": Vector3(-10, 3, -12), "look_poi": "grove", "look_offset": Vector3(0, 2, 0)},
	{"name": "vista", "poi": "crash_site", "offset": Vector3(40, 30, 60), "look_poi": "artifact", "look_offset": Vector3(0, 0, 0)},
]
const TIMES: Dictionary = {"day": 0.42, "dusk": 0.76, "night": 0.95}

var _args: Dictionary = {}


func _ready() -> void:
	_args = _parse(OS.get_cmdline_user_args())
	_run.call_deferred()


func _parse(args: PackedStringArray) -> Dictionary:
	var out: Dictionary = {}
	for a: String in args:
		var kv := a.trim_prefix("--")
		var eq := kv.find("=")
		out[kv.substr(0, eq) if eq >= 0 else kv] = kv.substr(eq + 1) if eq >= 0 else "true"
	return out


func _run() -> void:
	var size_parts := str(_args.get("size", "1600x900")).split("x")
	get_window().size = Vector2i(int(size_parts[0]), int(size_parts[1]))
	var out_dir := str(_args.get("out", "res://docs/screenshots"))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	var session := Session.new()
	session.name = "Session"
	session.save_root = "user://screenshot_saves"
	add_child(session)
	var err := session.start_solo({"world_name": "screenshots", "new": true, "seed": int(_args.get("seed", "1234"))},
		{"player_key": "local:screenshot", "display_name": "Camera"})
	if err != OK:
		printerr("could not start session")
		get_tree().quit(1)
		return
	for i in 30:
		await get_tree().process_frame
	var world := session.world
	var player := world.get_local_player()
	if player:
		player.input_locked = true
		player.set_physics_process(false)
		player.visible = false
	var cam := Camera3D.new()
	cam.fov = 70.0
	cam.far = 3000.0
	world.add_child(cam)
	cam.current = true
	world.time_service.paused = true
	for view: Dictionary in VIEWS:
		var target: Vector3 = world.environment.get_poi(view["look_poi"]) + (view["look_offset"] as Vector3)
		var p: Vector3 = world.environment.get_poi(view["poi"]) + (view["offset"] as Vector3)
		p.y = maxf(p.y, world.get_height(p.x, p.z) + 1.7)
		cam.global_position = p
		cam.look_at(target, Vector3.UP)
		for time_name: String in TIMES:
			world.time_service.set_time(TIMES[time_name])
			# Let fog/GI/TAA settle.
			for f in 45:
				await get_tree().process_frame
			var img := get_viewport().get_texture().get_image()
			var path := "%s/%s_%s.png" % [out_dir, view["name"], time_name]
			img.save_png(ProjectSettings.globalize_path(path))
			print("saved ", path)
	session.shutdown(false)
	get_tree().quit(0)
