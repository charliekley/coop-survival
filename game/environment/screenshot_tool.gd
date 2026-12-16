extends Node
## Dev tool: renders the environment from preset camera positions and saves PNGs.
##   xvfb-run -a godot --path . res://game/environment/screenshot_tool.tscn -- --out=docs/screenshots [--only=name] [--preset=high]
## Needs a real (non-headless) display server; not used by the game or the tests.

const SETTLE_FRAMES: int = 12
const WORLD_SEED: int = 1234
## name -> [time_of_day, camera position relative to a POI, POI name, look-at offset]
const SHOTS: Dictionary = {
	"crash_day": [0.42, Vector3(20, 5, 16), "crash_site", Vector3(-10, 2, -8)],
	"crash_sunset": [0.73, Vector3(20, 3, 16), "crash_site", Vector3(-10, 3, -8)],
	"crash_night": [0.02, Vector3(16, 3, 12), "crash_site", Vector3(-8, 2, -6)],
	"pod_day": [0.4, Vector3(5, 2.2, 4), "pod", Vector3(0, 1.4, 0)],
	"pod_night": [0.0, Vector3(5, 2.2, 4), "pod", Vector3(0, 1.4, 0)],
	"cave_day": [0.45, Vector3(24, 4, 10), "cave", Vector3(0, 3, 0)],
	"cave_night": [0.0, Vector3(16, 2.5, 8), "cave", Vector3(0, 2, 0)],
	"artifact_dusk": [0.78, Vector3(11, 2.5, 6), "artifact", Vector3(0, 2, 0)],
	"grove_night": [0.97, Vector3(14, 2, 10), "grove", Vector3(0, 3, 0)],
	"grove_day": [0.38, Vector3(14, 3, 10), "grove", Vector3(0, 3, 0)],
	"wreck_close": [0.4, Vector3(-4, 2.5, 8), "crash_site", Vector3(-13, 3, -9)],
	"sky_moon": [0.05, Vector3(10, 2, 8), "crash_site", Vector3.ZERO],
	"sky_sunset": [0.74, Vector3(10, 2, 8), "crash_site", Vector3.ZERO],
}

var _out: String = "docs/screenshots"
var _only: String = ""
var _preset: String = "medium"


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.get_slice("=", 1)
		elif arg.begins_with("--only="):
			_only = arg.get_slice("=", 1)
		elif arg.begins_with("--preset="):
			_preset = arg.get_slice("=", 1)
	_run()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(_out)
	var env := (load("res://game/environment/environment.tscn") as PackedScene).instantiate() as GameEnvironment
	add_child(env)
	var t0 := Time.get_ticks_msec()
	env.build(WORLD_SEED)
	print("build: %d ms" % (Time.get_ticks_msec() - t0))
	env.apply_graphics_preset(_preset)
	var cam := Camera3D.new()
	cam.fov = 75.0
	cam.far = 1500.0
	add_child(cam)
	cam.make_current()
	for shot: String in SHOTS:
		if _only != "" and _only != shot:
			continue
		var s: Array = SHOTS[shot]
		var poi := env.get_poi(s[2])
		env.set_time_of_day(s[0])
		var pos: Vector3 = poi + (s[1] as Vector3)
		pos.y = maxf(pos.y, env.get_height(pos.x, pos.z) + (s[1] as Vector3).y)
		cam.global_position = pos
		if shot == "sky_moon":
			cam.look_at(pos + env.get_moon_direction() * 100.0 + Vector3(0, -8, 0), Vector3.UP)
		elif shot == "sky_sunset":
			cam.look_at(pos + env.get_sun_direction() * 100.0 + Vector3(0, 6, 0), Vector3.UP)
		else:
			cam.look_at(poi + (s[3] as Vector3), Vector3.UP)
		for i in SETTLE_FRAMES:
			await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		var path := "%s/%s.png" % [_out, shot]
		img.save_png(path)
		print("saved %s" % path)
	get_tree().quit()
