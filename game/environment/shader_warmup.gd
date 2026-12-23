class_name ShaderWarmup
extends Node
## Draws the world under every combination of sun and moon light behind the loading screen, so the graphics driver
## compiles them there. Without it each creature froze the game when it first appeared, usually just
## after dark, and the OpenGL renderer rebuilt every material at the first dusk.
##
##   await ShaderWarmup.run(world)
##
## Purely visual: the replicated clock, the sounds and the player are left alone.

## Overview points: enough variety to see every ground, plant, wreck and machine material.
const OWN_VIEW := "player"
const VIEWS: PackedStringArray = [OWN_VIEW, "pod", "grove", "ore_field"]
const VIEW_OFFSET := Vector3(16.0, 13.0, 16.0)
## Frames per view: the first draws and compiles, the second lets shadows and lights catch up.
const FRAMES := 2
const CAST_DISTANCE := 11.0
const CAST_SPACING := 3.0
const CAST_FIT := 2.4
## Length (m) the horizon giant is shrunk to, and the share of storm dust drawn once.
const GIANT_FIT := 2.0
const DUST_SAMPLE := 0.05
## Held items with every kind of material the hand can show (the pouch is see-through).
const HELD_SAMPLES: PackedStringArray = ["water_pouch", "pickaxe", "build_tool", "scanner"]
const HELD_DISTANCE := 1.6
## Give up between views after this long; the rest then compiles during play as before.
const BUDGET_MS := 15000
## OpenGL compiles far more, but keeps the result on disk: one long first load instead of freezes in play.
const OPENGL_BUDGET_MS := 100000

var _budget_ms: int = BUDGET_MS
var _camera: Camera3D
var _cast: Node3D


## How long the warm-up may take on this renderer.
static func default_budget_ms() -> int:
	return OPENGL_BUDGET_MS if RenderingServer.get_current_rendering_method() == CrashGuard.COMPATIBILITY_METHOD \
		else BUDGET_MS


static func run(world: World, budget_ms: int = default_budget_ms()) -> void:
	if world == null or not world.is_inside_tree() or world.environment == null or not world.wants_visuals():
		return
	var warm := ShaderWarmup.new()
	warm._budget_ms = budget_ms
	world.add_child(warm)
	await warm._draw_looks(world)
	if is_instance_valid(warm):
		warm.queue_free()


func _draw_looks(world: World) -> void:
	var env := world.environment
	var player := world.get_local_player()
	var before := get_viewport().get_camera_3d()
	_camera = Camera3D.new()
	add_child(_camera)
	_camera.make_current()
	_cast = _build_cast()
	_camera.add_child(_cast)
	_add_rare_sights(world)
	_add_held_items()
	var lamp := SpotLight3D.new()
	lamp.shadow_enabled = true
	lamp.spot_range = 30.0
	_camera.add_child(lamp)
	var began := Time.get_ticks_msec()
	var hours := env.distinct_light_hours()
	# With and without a shadowed lamp, even where one hour covers every sky (SkyDirector.single_light).
	for look: int in maxi(hours.size(), 2):
		env.preview_time(hours[look % hours.size()])
		lamp.visible = look % 2 == 0
		for view: String in VIEWS:
			if view != OWN_VIEW:
				_camera.make_current()
				_aim(env, env.get_poi(view))
			elif is_instance_valid(player) and player.is_inside_tree():
				player.camera.make_current()
			for i in FRAMES:
				await get_tree().process_frame
				if not _still_running(world):
					return
			if Time.get_ticks_msec() - began > _budget_ms:
				break
		if Time.get_ticks_msec() - began > _budget_ms:
			break
	env.end_preview()
	if is_instance_valid(player) and player.is_inside_tree():
		player.camera.make_current()
	elif is_instance_valid(before) and before.is_inside_tree():
		before.make_current()
	await get_tree().process_frame


func _still_running(world: World) -> bool:
	return is_inside_tree() and is_instance_valid(world) and world.is_inside_tree() \
		and not world.is_queued_for_deletion()


func _aim(env: GameEnvironment, at: Vector3) -> void:
	var eye := at + VIEW_OFFSET
	eye.y = maxf(eye.y, env.get_height(eye.x, eye.z) + 3.0)
	_camera.look_at_from_position(eye, at, Vector3.UP)


## What a new world shows only hours later: the giant on the horizon and blown dust.
func _add_rare_sights(world: World) -> void:
	if world.creatures != null and world.creatures.giant != null:
		var body := world.creatures.giant.sample_body()
		if body.mesh != null:
			var size := maxf(body.mesh.get_aabb().size.length(), 0.01)
			body.scale = Vector3.ONE * GIANT_FIT / size
			body.position = Vector3(0.0, 1.5, -CAST_DISTANCE)
		_cast.add_child(body)
	# Its own cloud: WeatherView keeps resetting the world's to today's weather.
	var dust := StormDust.new()
	_camera.add_child(dust)
	dust.set_amount_fraction(DUST_SAMPLE)


## The first water pouch in the hand froze the game for over a second.
func _add_held_items() -> void:
	for i in HELD_SAMPLES.size():
		var model := HeldItemModels.build(Content.get_item(HELD_SAMPLES[i]))
		model.position = Vector3((i - (HELD_SAMPLES.size() - 1) * 0.5) * 0.4, -0.4, -HELD_DISTANCE)
		_cast.add_child(model)


## One of each creature, small and in view, since they first appear after dark.
func _build_cast() -> Node3D:
	var root := Node3D.new()
	var x := -1.5 * CAST_SPACING
	for id: String in Content.creatures:
		var def: CreatureDef = Content.creatures[id]
		var path := CreatureModel.path_for(id, def.params)
		if path == "" or not ResourceLoader.exists(path):
			continue
		var model := CreatureModel.load_model(path)
		if model == null or model.root == null:
			continue
		var holder := Node3D.new()
		holder.position = Vector3(x, -1.0, -CAST_DISTANCE)
		holder.scale = Vector3.ONE * CAST_FIT / CAST_DISTANCE
		holder.add_child(model.root)
		root.add_child(holder)
		x += CAST_SPACING * 0.5
	return root
