class_name FrameGovernor
extends Node
## Keeps weak GPUs away from the overload that makes a driver reset: caps the frame rate, idles when
## the window is in the background, and lowers the 3D resolution while frames stay slow.
##
## Steps down after a few seconds of slow frames and back up only after a long quiet spell. Every
## recovery that fails doubles the wait before the next, so the resolution never see-saws.
## Lives under GameEnvironment on visual sessions; the "adaptive_resolution" setting turns scaling off.

signal scale_changed(factor: float)

## Fractions of the resolution chosen by the preset or the player.
const STEPS: PackedFloat32Array = [1.0, 0.88, 0.76, 0.65]
const SLOW_FRAME_S := 1.0 / 28.0
const FAST_FRAME_S := 1.0 / 48.0
const WINDOW_S := 3.0
const RECOVER_S := 30.0
## Ignore loading and the first shader compiles.
const WARMUP_S := 10.0
## A single longer frame is a hitch (save, shader, alt-tab), not GPU load.
const HITCH_S := 0.25
const INTEGRATED_FPS := 60
const BACKGROUND_FPS := 15

var step: int = 0
var scaling_enabled: bool = true
var _warmup: float = WARMUP_S
var _elapsed: float = 0.0
var _frames: int = 0
var _fast_for: float = 0.0
var _recover_after: float = RECOVER_S
var _fps_limit: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_fps_limit = INTEGRATED_FPS if GpuInfo.is_integrated_gpu() else 0
	Engine.max_fps = _fps_limit
	scaling_enabled = bool(Settings.get_value("adaptive_resolution"))
	Settings.changed.connect(_on_setting_changed)


func _exit_tree() -> void:
	Engine.max_fps = 0


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		Engine.max_fps = BACKGROUND_FPS
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		Engine.max_fps = _fps_limit
		restart_window()


func _process(delta: float) -> void:
	if scaling_enabled and Engine.max_fps != BACKGROUND_FPS and not get_tree().paused:
		sample(delta)


func factor() -> float:
	return STEPS[step]


## Forget recent frames (after a preset change, a focus change, ...).
func restart_window() -> void:
	_elapsed = 0.0
	_frames = 0
	_fast_for = 0.0


func reset() -> void:
	restart_window()
	_warmup = WARMUP_S
	_recover_after = RECOVER_S
	_set_step(0)


## One rendered frame that took `delta` seconds.
func sample(delta: float) -> void:
	if _warmup > 0.0:
		_warmup -= delta
		return
	if delta > HITCH_S:
		return
	_elapsed += delta
	_frames += 1
	if _elapsed < WINDOW_S:
		return
	var average := _elapsed / float(_frames)
	var span := _elapsed
	_elapsed = 0.0
	_frames = 0
	if average > SLOW_FRAME_S:
		_fast_for = 0.0
		if step < STEPS.size() - 1:
			_set_step(step + 1)
	elif average < FAST_FRAME_S and step > 0:
		_fast_for += span
		if _fast_for >= _recover_after:
			_fast_for = 0.0
			_recover_after *= 2.0
			_set_step(step - 1)
	else:
		_fast_for = 0.0


func _set_step(value: int) -> void:
	if value == step:
		return
	step = value
	scale_changed.emit(factor())


func _on_setting_changed(key: String, value: Variant) -> void:
	if key == "adaptive_resolution":
		scaling_enabled = bool(value)
		reset()
	elif key in ["graphics_preset", "render_scale", "safe_graphics"]:
		reset()
