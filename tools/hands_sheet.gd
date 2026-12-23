extends Node
## Contact sheets of the first-person hands, plus a check of the real skinned arm mesh (pose_audit.gd
## only tests the held items' boxes). Needs a renderer; no world is loaded, so it takes under a minute:
##   xvfb-run -a godot --rendering-method gl_compatibility --path . res://tools/hands_sheet.tscn -- \
##     --out=/tmp/hands [--set=items|poses|gestures] [--fov=80] [--size=480x270] [--only=knife,scanner] [--night]
## items = every item at rest; poses = one item per grip through every motion; gestures = the left hand.
## --night = dark scene with the player's flashlight on, to check the hands do not burn out
## (add --raw to see them in the full beam).

const COLUMNS := 6
const POSE_ITEMS: Array[String] = ["pickaxe", "light_pick", "heavy_pick", "mining_drill", "survival_knife", "scanner",
	"build_tool", "recon_drone", "ration_bar", "water_pouch", "medkit", "o2_tank", "scrap_metal"]
const POSES: Array[String] = ["equip:0.3", "equip:0.6", "walk:0.0", "walk:0.25", "walk:0.5", "sprint:0.0",
	"sprint:0.25", "sprint:0.5", "down:1", "jump:0", "jump:1", "look:-1", "look:1", "use:0.2", "use:0.4",
	"use:0.5", "use:0.6", "use:0.75", "hold:0.5", "hold:1"]

var _args: Dictionary = {}
var _camera: Camera3D
var _vm: Viewmodel
var _tiles: Array[Image] = []
var _size := Vector2i(480, 270)


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	if _args.has("size"):
		var wh := str(_args.size).split("x")
		_size = Vector2i(int(wh[0]), int(wh[1]))
	_run.call_deferred()


func _run() -> void:
	var view := SubViewport.new()
	view.size = _size
	view.own_world_3d = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(view)
	_stage(view)
	_camera = Camera3D.new()
	_camera.near = 0.05
	_camera.fov = float(_args.get("fov", "80"))
	view.add_child(_camera)
	_camera.make_current()
	_vm = Viewmodel.new()
	_camera.add_child(_vm)
	_vm.set_process(false)
	if _args.has("night"):
		var player := (load("res://game/player/player.tscn") as PackedScene).instantiate()
		var torch := player.get_node("Head/Flashlight").duplicate() as SpotLight3D
		player.free()
		torch.visible = true
		_camera.add_child(torch)
		if not _args.has("raw"):
			_vm.set_torch(torch, true)
	var labels: Array[String] = []
	var kind := str(_args.get("set", "poses"))
	var ids: Array[String] = []
	if _args.has("only"):
		ids.assign(Array(str(_args.only).split(",")))
	elif kind == "items":
		ids.assign(Content.items.keys())
	else:
		ids = POSE_ITEMS
	for id: String in ids:
		var def := Content.get_item(id)
		if def == null:
			print("No item ", id)
			continue
		_vm.set_item(def, HeldItemModels.build(def))
		var poses: Array[String] = ["rest:0"]
		if kind == "poses":
			poses.append_array(POSES)
		elif kind == "gestures":
			poses = ["tap:0.3", "tap:0.55", "tap:0.8", "gather:0.4", "gather:0.6", "crate:0.6"]
		for p: String in poses:
			if not _pose(p):
				continue
			await _shoot(view)
			labels.append("%s %s" % [id, p])
		_vm.set_item(null, null)
	_save(kind, labels)
	get_tree().quit()


func _stage(view: SubViewport) -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.42, 0.47, 0.5)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.75, 0.8, 0.9)
	env.environment.ambient_light_energy = 0.6
	view.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.9, 0.7, 0.0)
	sun.light_energy = 1.3
	if _args.has("night"):
		env.environment.background_color = Color(0.02, 0.03, 0.07)
		env.environment.ambient_light_color = Color(0.3, 0.4, 0.8)
		env.environment.ambient_light_energy = 0.35
		sun.light_energy = 0.08
	view.add_child(sun)


## Puts the hands in "name:t"; false when this item never makes that motion.
func _pose(spec: String) -> bool:
	var kind := spec.get_slice(":", 0)
	var t := float(spec.get_slice(":", 1))
	if kind == "use" and not _vm.profile.has_use_motion():
		return false
	if kind == "hold" and not (_vm.profile.hold_on_primary or _vm.profile.hold_when_placing):
		return false
	_vm._finish_gesture()
	_vm._time = 0.0
	_vm._equip_t = t if kind == "equip" else 1.0
	_vm._sprint = 1.0 if kind == "sprint" else 0.0
	_vm._walk = 1.0 if kind in ["walk", "sprint"] else 0.0
	_vm._bob_phase = TAU * t
	_vm._clearance = t if kind == "down" else 0.0
	_vm._lift = lerpf(-_vm.config.jump_lag, _vm.config.landing_rebound, t) if kind == "jump" else 0.0
	_vm._lag = Vector2.ONE * _vm.config.look_sway_max * t if kind == "look" else Vector2.ZERO
	_vm._use_t = t if kind == "use" else -1.0
	_vm._hold = t if kind == "hold" else 0.0
	if kind in ["tap", "gather", "crate"]:
		_vm.gesture(kind)
		_vm._gesture_t = t
	_vm._apply()
	return true


func _shoot(view: SubViewport) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_tiles.append(view.get_texture().get_image())


func _save(kind: String, labels: Array[String]) -> void:
	var out := str(_args.get("out", "user://hands"))
	DirAccess.make_dir_recursive_absolute(out)
	var rows := ceili(float(_tiles.size()) / COLUMNS)
	var sheet := Image.create(COLUMNS * _size.x, maxi(rows, 1) * _size.y, false, Image.FORMAT_RGB8)
	for i in _tiles.size():
		_tiles[i].convert(Image.FORMAT_RGB8)
		sheet.blit_rect(_tiles[i], Rect2i(Vector2i.ZERO, _size), Vector2i(i % COLUMNS, i / COLUMNS) * _size)
	sheet.save_png(out.path_join(kind + ".png"))
	var f := FileAccess.open(out.path_join(kind + ".txt"), FileAccess.WRITE)
	f.store_string("\n".join(labels))
	print("Saved %d tiles to %s" % [_tiles.size(), out.path_join(kind + ".png")])
