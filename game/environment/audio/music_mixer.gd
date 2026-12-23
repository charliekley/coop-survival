class_name MusicMixer
extends RefCounted
## Pure logic of the adaptive score: which loops should sound, how loud, and when there is silence.
## MusicDirector feeds it what is going on; it decides on bar lines and fades over whole bars.

## The stacked loops, in this order (file names in assets/audio/music).
enum Layer { DAY, NIGHT, HOME, MEADOW, GROVE, BADLANDS, BARRENS, TENSION, AWE, COUNT }
const FILES: PackedStringArray = ["day", "night", "home", "meadow", "grove", "badlands", "barrens", "tension", "awe"]
const SILENT: float = 0.001

# What is going on around the listener.
var night: float = 0.0
var biomes: Vector4 = Vector4(1, 0, 0, 0)
var home: bool = false
var danger: float = 0.0
var awe: float = 0.0

var config: MusicConfig
var rng := RandomNumberGenerator.new()
## Linear gain of each layer now, and where it is heading.
var gains := PackedFloat32Array()
var targets := PackedFloat32Array()
## Whether music should be sounding at all (exploration cue, danger or awe).
var playing: bool = false

var _cue: bool = false
var _cue_left: float = 0.0
var _danger_hold: float = 0.0
var _tense: bool = false
var _last_bar: int = -1


func setup(p_config: MusicConfig, seed_value: int) -> void:
	config = p_config
	rng.seed = seed_value
	gains.resize(Layer.COUNT)
	targets.resize(Layer.COUNT)
	gains.fill(0.0)
	targets.fill(0.0)
	_cue = false
	_cue_left = config.first_wait_s


func bar_seconds() -> float:
	return config.loop_s / maxf(1.0, config.bars)


func is_tense() -> bool:
	return _tense


func is_silent() -> bool:
	for g: float in gains:
		if g > SILENT:
			return false
	return true


## One frame. `position` = seconds into the loop (ignored while silent). Returns true when the mix was
## re-planned (a bar line, a danger beat, or music starting from silence).
func advance(delta: float, position: float) -> bool:
	_cue_left -= delta
	if _cue_left <= 0.0:
		_cue = not _cue
		var span := config.play_s if _cue else config.rest_s
		_cue_left = rng.randf_range(span.x, maxf(span.x, span.y))
	_danger_hold = config.danger_hold_s if danger >= config.danger_start else maxf(0.0, _danger_hold - delta)
	var threatened := _danger_hold > 0.0
	var bar := int(position / bar_seconds())
	var replan := false
	if not playing:
		# Out of silence the loop starts from its first bar, whenever it is wanted.
		if _cue or threatened or awe > 0.0:
			playing = true
			replan = true
			_last_bar = 0
	elif bar != _last_bar:
		_last_bar = bar
		replan = true
	elif threatened and not _tense and on_beat(position):
		replan = true
	if replan:
		_plan(threatened)
	_fade(delta)
	if playing and not replan and not (_cue or threatened or awe > 0.0) and is_silent():
		playing = false
		_last_bar = -1
	return replan


func on_beat(position: float) -> bool:
	var beat := bar_seconds() / maxf(1.0, config.beats)
	return fposmod(position, beat) < beat * 0.25


func _plan(threatened: bool) -> void:
	targets.fill(0.0)
	_tense = threatened
	var any := _cue or threatened or awe > 0.0
	if not any:
		return
	var bed := config.bed_gain
	var colour := config.biome_gain if _cue else 0.0
	if home:
		targets[Layer.HOME] = config.home_gain if not threatened else config.danger_bed_gain
		bed *= config.home_bed_gain
		colour = 0.0
	if awe > 0.0:
		targets[Layer.AWE] = awe
		bed *= config.awe_bed_gain
		colour *= 1.0 - awe
	if threatened:
		targets[Layer.TENSION] = lerpf(0.6, 1.0, clampf(danger, 0.0, 1.0))
		bed *= config.danger_bed_gain
		colour = 0.0
	targets[Layer.DAY] = bed * (1.0 - night)
	targets[Layer.NIGHT] = bed * night
	# Only the biome you are really in gets its colour: two melodies at once would be a muddle.
	var best := biomes.max_axis_index()
	targets[Layer.MEADOW + best] = colour * smoothstep(0.35, 0.75, biomes[best])


func _fade(delta: float) -> void:
	var slow := delta / maxf(0.05, config.fade_bars * bar_seconds())
	var fast := delta / maxf(0.05, config.danger_fade_bars * bar_seconds())
	for i in Layer.COUNT:
		var rate := fast if i == Layer.TENSION and targets[i] > gains[i] else slow
		gains[i] = move_toward(gains[i], targets[i], rate)


## 0..1 danger from one hunter at `distance` (see MusicDirector).
static func danger_at(distance: float, near: float, far: float) -> float:
	return 1.0 - smoothstep(near, maxf(near + 0.1, far), distance)
