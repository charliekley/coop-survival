class_name Descent
extends CanvasLayer
## Small loading layer. Startup keeps its synchronous API. World builders report progress
## between batches so the 2D canvas can be presented even before normal processing resumes.
const BACK := Color(0.024,0.053,0.084)
const INTERVAL := 33333
var _start: int
var _last := 0
var _art: ShaderMaterial
var _progress := 0.0
var _prior := false
var _busy := false
var _note: Label


func _ready() -> void:
	layer = 100
	add_to_group(&"world_descent")
	_start = Time.get_ticks_usec()
	_prior = get_viewport().disable_3d
	get_viewport().disable_3d = true
	var bg := ColorRect.new()
	bg.color = BACK
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var art := ColorRect.new()
	bg.add_child(art)
	art.set_anchors_preset(Control.PRESET_CENTER)
	art.position = bg.size * 0.5 - Vector2(260,190)
	art.size = Vector2(520,310)
	_art = ShaderMaterial.new()
	_art.shader = preload("res://ui/descent.gdshader")
	art.material = _art
	var text := Label.new()
	text.text = "L  A  N  D  F  A  L  L"
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text.add_theme_font_size_override(&"font_size", 16)
	text.add_theme_color_override(&"font_color", Color("a2c5cf"))
	art.add_child(text)
	text.position = Vector2(0,315)
	text.size.x = 520
	_note = Label.new()
	_note.text = "Preparing graphics. The first launch can take a minute or two."
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_note.add_theme_font_size_override(&"font_size", 14)
	_note.add_theme_color_override(&"font_color", Color("6f8f99"))
	_note.hide()
	art.add_child(_note)
	_note.position = Vector2(0, 350)
	_note.size.x = 520


func _process(_delta: float) -> void:
	_art.set_shader_parameter("seconds", (Time.get_ticks_usec() - _start) * 0.000001)


func advance(progress: float) -> void:
	var now := Time.get_ticks_usec()
	_progress = maxf(progress, _progress)
	if _busy or (now - _last < INTERVAL and progress < 1.0):
		return
	_busy = true
	_last = now
	_art.set_shader_parameter("seconds", (now - _start) * 0.000001)
	_art.set_shader_parameter("approach", _progress)
	DisplayServer.process_events()
	RenderingServer.force_draw(true)
	_busy = false


## `world`: when given, its materials are compiled behind this screen first (ShaderWarmup).
func finish(ok: bool, world: World = null) -> void:
	if ok:
		advance(1.0)
	get_viewport().disable_3d = _prior
	if ok and world != null:
		_note.show()
		await ShaderWarmup.run(world)
	remove_from_group(&"world_descent")
	if ok:
		await RenderingServer.frame_post_draw
		var fade := create_tween()
		fade.tween_property(get_child(0), "modulate:a", 0.0, 0.32)
		await fade.finished
	queue_free()
