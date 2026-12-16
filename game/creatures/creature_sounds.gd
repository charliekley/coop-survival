class_name CreatureSounds
extends RefCounted
## Client-side creature audio (presentation only, like CreatureVisuals). Each creature has a voice
## (`params.voice`, else one per behaviour) that turns replicated `anim` changes and timers into sounds:
## stalkers call in the distance while they prowl, click and rustle while they creep up, shriek when they
## charge, snarl on the pounce and hiss when a light hits them; ambushers clack/rumble as they unfold;
## swarms shimmer; leviathans moan and thud. Synthesized here (no asset files) and cached: the cache is
## immutable shared data, not session state. Existing library sounds (`Sfx`) are reused where they fit.

const SAMPLE_RATE: int = 22050
const BUS := &"SFX"
## Pitch spread of every one-shot (cosmetic).
const PITCH_SPREAD: float = 0.08

## Synthesized sound ids -> [length s, volume dB, max distance m, unit size].
const SOUNDS := {
	"stalker_call": [2.6, 2.0, 140.0, 24.0],
	"stalker_click": [0.45, -6.0, 22.0, 5.0],
	"stalker_shriek": [0.8, 2.0, 70.0, 14.0],
	"stalker_hiss": [0.55, -2.0, 30.0, 8.0],
	"grazer_trill": [0.35, -8.0, 22.0, 5.0],
	"mantis_clack": [0.4, -2.0, 35.0, 8.0],
	"mantis_swish": [0.3, -4.0, 25.0, 6.0],
	"maw_rumble": [1.0, 2.0, 40.0, 10.0],
	"maw_roar": [1.1, 4.0, 60.0, 14.0],
	"swarm_shimmer": [1.0, -10.0, 18.0, 4.0],
	"titan_moan": [3.2, 4.0, 160.0, 30.0],
	"titan_step": [0.5, -2.0, 70.0, 16.0],
}
## Library sounds (assets/audio/sound_library.tres).
const LIB_HIT := "creature_hit"
const LIB_GROWL := "creature_predator_growl"
const LIB_GRAZER := "creature_grazer"

## Voice -> timers {sound: [min s, max s]} and anim triggers {anim: sound}.
const CALL_TIMES := {
	"stalker": {"stalker_call": [25.0, 60.0]},
	"drifter": {LIB_GRAZER: [8.0, 20.0]},
	"trill": {"grazer_trill": [5.0, 14.0]},
	"titan": {"titan_moan": [14.0, 32.0]},
	"maw": {},
	"mantis": {},
	"crawler": {},
	"swarm": {},
}
## The first stalker call of a fresh spawn comes soon, so nightfall sounds like nightfall.
const FIRST_CALL_MAX: float = 8.0
const STALK_CLICK_MIN: float = 1.4
const STALK_CLICK_MAX: float = 3.5
const TITAN_STEP_TIME: float = 1.7
const SHRIEK_COOLDOWN: float = 4.0

static var _cache: Dictionary = {}

var _c: Creature
var _voice: String = ""
var _timers: Dictionary = {}
var _click_t: float = 0.0
var _step_t: float = 0.0
var _shriek_cd: float = 0.0
var _last_anim: int = -1
var _loop: AudioStreamPlayer3D
var _rng := RandomNumberGenerator.new()


func _init(c: Creature) -> void:
	_c = c
	_voice = voice_for(c.def)
	_rng.seed = c.entity_id * 31 + 7
	var times: Dictionary = CALL_TIMES.get(_voice, {})
	for id: String in times:
		var r: Array = times[id]
		_timers[id] = _rng.randf_range(0.0, FIRST_CALL_MAX) if _voice == "stalker" else _rng.randf_range(r[0], r[1])


## The voice of a creature def: `params.voice`, else by behaviour.
static func voice_for(def: CreatureDef) -> String:
	if def.params.has("voice"):
		return str(def.params["voice"])
	match def.behaviour:
		Creature.GRAZER:
			return "drifter"
		Creature.PREDATOR:
			return "stalker"
		Creature.SWARM:
			return "swarm"
		Creature.TITAN:
			return "titan"
		Creature.AMBUSHER:
			return "mantis"
		_:
			return "crawler"


func on_hit() -> void:
	Sfx.play_3d(_c, LIB_HIT, _c.global_position)


## Per frame with the replicated anim.
func update(delta: float, anim: int) -> void:
	if not Sfx.is_available():
		return
	var changed := anim != _last_anim
	var prev := _last_anim
	_last_anim = anim
	_shriek_cd -= delta
	if anim == CreatureAI.Anim.DEAD:
		if changed:
			Sfx.stop(_loop)
			_loop = null
		return
	if anim == CreatureAI.Anim.SLEEP:
		return
	# RUN is replicated, so a startled animal sounds the same on each peer.
	if anim == CreatureAI.Anim.RUN and _voice in ["trill", "drifter"]:
		if changed and _shriek_cd <= 0.0:
			_shriek_cd = 6.0
			var call := "grazer_trill" if _voice == "trill" else LIB_GRAZER
			_timers[call] = 5.0
			var alarm := play(_c, call) if _voice == "trill" else Sfx.play_3d(_c, call, _c.global_position)
			if alarm != null:
				alarm.pitch_scale *= 1.48 if _c.nest_slot == 1 else 1.28
				alarm.volume_db -= 4.0
		return
	if _voice == "trill" and changed and anim == CreatureAI.Anim.GREET:
		_play_any("grazer_trill")
		_timers["grazer_trill"] = 7.0
	if _voice == "swarm" and _loop == null and _c.is_inside_tree():
		_loop = play(_c, "swarm_shimmer", true)
	var times: Dictionary = CALL_TIMES.get(_voice, {})
	for id: String in times:
		_timers[id] = float(_timers[id]) - delta
		if float(_timers[id]) <= 0.0:
			var r: Array = times[id]
			_timers[id] = _rng.randf_range(r[0], r[1])
			# Stalkers only call while prowling, never while creeping up on you.
			if _voice != "stalker" or anim == CreatureAI.Anim.IDLE or anim == CreatureAI.Anim.WALK:
				_play_any(id)
	match _voice:
		"stalker", "crawler":
			_predator(anim, prev, changed, delta)
		"mantis":
			if changed and anim == CreatureAI.Anim.EMERGE:
				play(_c, "mantis_clack")
			elif changed and anim == CreatureAI.Anim.ATTACK:
				play(_c, "mantis_swish")
		"maw":
			if changed and anim == CreatureAI.Anim.EMERGE:
				play(_c, "maw_rumble")
			elif changed and anim == CreatureAI.Anim.ATTACK:
				play(_c, "maw_roar")
		"titan":
			if anim == CreatureAI.Anim.WALK:
				_step_t -= delta
				if _step_t <= 0.0:
					_step_t = TITAN_STEP_TIME
					play(_c, "titan_step")


func _predator(anim: int, prev: int, changed: bool, delta: float) -> void:
	if _voice == "crawler":
		if changed and anim == CreatureAI.Anim.RUN and _shriek_cd <= 0.0:
			Sfx.play_3d(_c, LIB_GROWL, _c.global_position)
			_shriek_cd = SHRIEK_COOLDOWN
		return
	if anim == CreatureAI.Anim.STALK:
		_click_t -= delta
		if _click_t <= 0.0:
			_click_t = _rng.randf_range(STALK_CLICK_MIN, STALK_CLICK_MAX)
			play(_c, "stalker_click")
	if not changed:
		return
	match anim:
		CreatureAI.Anim.RUN:
			if _shriek_cd <= 0.0 and prev != CreatureAI.Anim.POUNCE:
				play(_c, "stalker_shriek")
				_shriek_cd = SHRIEK_COOLDOWN
		CreatureAI.Anim.POUNCE:
			Sfx.play_3d(_c, LIB_GROWL, _c.global_position)
		CreatureAI.Anim.FLINCH:
			play(_c, "stalker_hiss")


func _play_any(id: String) -> void:
	if SOUNDS.has(id):
		var voice := play(_c, id)
		if voice != null and _c.nest_slot == 1:
			voice.pitch_scale *= 1.22
	else:
		Sfx.play_3d(_c, id, _c.global_position)


## Plays a synthesized sound at the creature (child of it, so it follows). Null headless.
static func play(parent: Node3D, id: String, loop: bool = false) -> AudioStreamPlayer3D:
	if not Sfx.is_available() or parent == null or not parent.is_inside_tree() or not SOUNDS.has(id):
		return null
	var spec: Array = SOUNDS[id]
	var p := AudioStreamPlayer3D.new()
	p.stream = Sfx.make_looping(stream(id)) if loop else stream(id)
	p.bus = BUS
	p.volume_db = float(spec[1])
	p.max_distance = float(spec[2])
	p.unit_size = float(spec[3])
	p.pitch_scale = 1.0 + randf_range(-PITCH_SPREAD, PITCH_SPREAD)
	parent.add_child(p)
	if not loop:
		p.finished.connect(p.queue_free)
	p.play()
	return p


## The synthesized stream for `id` (built on first use, then cached). Works headless (tests).
static func stream(id: String) -> AudioStreamWAV:
	if _cache.has(id):
		return _cache[id]
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = _encode(_synth(id, float((SOUNDS[id] as Array)[0])))
	_cache[id] = wav
	return wav


static func clear_cache() -> void:
	_cache.clear()


static func _encode(samples: PackedFloat32Array) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(samples.size() * 2)
	for i in samples.size():
		out.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	return out


# --- Synthesis ----------------------------------------------------------------------------------------

static func _synth(id: String, length: float) -> PackedFloat32Array:
	var n := int(length * SAMPLE_RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(id)
	match id:
		"stalker_call":
			_wail(s, rng)
		"stalker_click":
			_clicks(s, rng, 5, 0.004, 0.07, 2600.0)
		"stalker_shriek":
			_shriek(s, rng)
		"stalker_hiss":
			_noise_burst(s, rng, 0.05, 0.85, 0.35)
		"grazer_trill":
			_trill(s)
		"mantis_clack":
			_clicks(s, rng, 3, 0.02, 0.1, 420.0)
		"mantis_swish":
			_noise_burst(s, rng, 0.12, 0.6, 0.6)
		"maw_rumble":
			_rumble(s, rng, 0.9)
		"maw_roar":
			_roar(s, rng)
		"swarm_shimmer":
			_shimmer(s, rng, length)
		"titan_moan":
			_moan(s)
		"titan_step":
			_thump(s, rng)
	_normalize(s, 0.9)
	return s


static func _env(t: float, attack: float, length: float) -> float:
	if t < attack:
		return t / attack
	return clampf(1.0 - (t - attack) / maxf(length - attack, 0.001), 0.0, 1.0)


## Eerie two-voice falling wail with vibrato and a long echo: the stalker's distant call.
static func _wail(s: PackedFloat32Array, rng: RandomNumberGenerator) -> void:
	var n := s.size()
	var length := float(n) / SAMPLE_RATE
	var ph1 := 0.0
	var ph2 := 0.0
	for i in n:
		var t := float(i) / SAMPLE_RATE
		var k := t / length
		var vib := sin(TAU * 5.5 * t) * 12.0 * k
		var f := lerpf(560.0, 330.0, k * k) + vib
		ph1 += TAU * f / SAMPLE_RATE
		ph2 += TAU * f * 1.059 / SAMPLE_RATE
		var v := sin(ph1) + 0.45 * sin(2.0 * ph1) + 0.5 * sin(ph2) + 0.2 * sin(3.0 * ph2)
		v += rng.randf_range(-0.15, 0.15)
		s[i] = v * _env(t, 0.35, length) * 0.35
	_echo(s, 0.23, 0.45, 3)


## Sharp clicks: `count` short ringing bursts `spacing` s apart.
static func _clicks(s: PackedFloat32Array, rng: RandomNumberGenerator, count: int, burst: float, spacing: float,
		ring: float) -> void:
	for c in count:
		var start := int((float(c) * spacing + rng.randf_range(0.0, spacing * 0.4)) * SAMPLE_RATE)
		var burst_len := int(burst * 6.0 * SAMPLE_RATE)
		for j in burst_len:
			var i := start + j
			if i >= s.size():
				break
			var t := float(j) / SAMPLE_RATE
			var e := exp(-t / burst)
			s[i] += (rng.randf_range(-1.0, 1.0) * 0.6 + sin(TAU * ring * t)) * e


static func _shriek(s: PackedFloat32Array, rng: RandomNumberGenerator) -> void:
	var n := s.size()
	var length := float(n) / SAMPLE_RATE
	var ph := 0.0
	for i in n:
		var t := float(i) / SAMPLE_RATE
		var k := t / length
		var f := 900.0 + 600.0 * sin(PI * k) + sin(TAU * 31.0 * t) * 120.0
		ph += TAU * f / SAMPLE_RATE
		var saw := fposmod(ph / TAU, 1.0) * 2.0 - 1.0
		var v := saw * 0.6 + sin(ph * 1.5) * 0.3 + rng.randf_range(-0.5, 0.5)
		s[i] = v * _env(t, 0.04, length)


## Shaped noise: attack/decay fractions of the length, `tone` 0..1 low-pass smoothing.
static func _noise_burst(s: PackedFloat32Array, rng: RandomNumberGenerator, attack: float, sustain: float,
		tone: float) -> void:
	var n := s.size()
	var length := float(n) / SAMPLE_RATE
	var lp := 0.0
	for i in n:
		var t := float(i) / SAMPLE_RATE
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 1.0 - tone)
		var e := _env(t, attack * length, length) * (sustain + (1.0 - sustain) * (1.0 - t / length))
		s[i] = lp * e


static func _trill(s: PackedFloat32Array) -> void:
	var n := s.size()
	var length := float(n) / SAMPLE_RATE
	var ph := 0.0
	for i in n:
		var t := float(i) / SAMPLE_RATE
		var f := 1100.0 + 500.0 * (t / length)
		ph += TAU * f / SAMPLE_RATE
		var am := 0.5 + 0.5 * sin(TAU * 24.0 * t)
		s[i] = sin(ph) * am * _env(t, 0.03, length)


static func _rumble(s: PackedFloat32Array, rng: RandomNumberGenerator, smooth: float) -> void:
	var n := s.size()
	var length := float(n) / SAMPLE_RATE
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		var t := float(i) / SAMPLE_RATE
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 1.0 - smooth)
		lp2 = lerpf(lp2, lp, 1.0 - smooth)
		# Swells toward the end: something is coming up.
		s[i] = (lp2 * 6.0 + sin(TAU * 38.0 * t) * 0.4) * (t / length)


static func _roar(s: PackedFloat32Array, rng: RandomNumberGenerator) -> void:
	var n := s.size()
	var length := float(n) / SAMPLE_RATE
	var ph := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / SAMPLE_RATE
		var f := 95.0 - 30.0 * (t / length) + sin(TAU * 13.0 * t) * 8.0
		ph += TAU * f / SAMPLE_RATE
		var saw := fposmod(ph / TAU, 1.0) * 2.0 - 1.0
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.4)
		s[i] = (saw * 0.7 + lp * 0.6) * _env(t, 0.05, length)


## Seamless loop of faint high partials with flickering amplitude (whole cycles over the loop length).
static func _shimmer(s: PackedFloat32Array, rng: RandomNumberGenerator, length: float) -> void:
	var partials: Array[Vector3] = []   # cycles, flicker cycles, phase
	for k in 6:
		partials.append(Vector3(roundf(rng.randf_range(2200.0, 4200.0) * length), roundf(rng.randf_range(6.0, 14.0) * length),
				rng.randf() * TAU))
	var n := s.size()
	for i in n:
		var u := float(i) / float(n)
		var v := 0.0
		for pt in partials:
			v += sin(TAU * pt.x * u + pt.z) * (0.5 + 0.5 * sin(TAU * pt.y * u + pt.z * 2.0))
		s[i] = v


static func _moan(s: PackedFloat32Array) -> void:
	var n := s.size()
	var length := float(n) / SAMPLE_RATE
	var ph := 0.0
	for i in n:
		var t := float(i) / SAMPLE_RATE
		var k := t / length
		var f := 52.0 + 14.0 * sin(PI * k)
		ph += TAU * f / SAMPLE_RATE
		var v := sin(ph) + 0.6 * sin(2.0 * ph) + 0.35 * sin(3.0 * ph) + 0.2 * sin(5.0 * ph)
		s[i] = v * _env(t, 0.8, length)
	_echo(s, 0.31, 0.35, 2)


static func _thump(s: PackedFloat32Array, rng: RandomNumberGenerator) -> void:
	var lp := 0.0
	for i in s.size():
		var t := float(i) / SAMPLE_RATE
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.15)
		s[i] = (sin(TAU * (48.0 - 20.0 * t) * t) + lp * 2.0) * exp(-t / 0.12)


static func _echo(s: PackedFloat32Array, delay: float, gain: float, taps: int) -> void:
	var d := int(delay * SAMPLE_RATE)
	for tap in range(1, taps + 1):
		var g := pow(gain, float(tap))
		for i in range(s.size() - 1, d * tap - 1, -1):
			s[i] += s[i - d * tap] * g


static func _normalize(s: PackedFloat32Array, peak: float) -> void:
	var m := 0.0
	for v in s:
		m = maxf(m, absf(v))
	if m <= 0.0:
		return
	var k := peak / m
	for i in s.size():
		s[i] *= k
