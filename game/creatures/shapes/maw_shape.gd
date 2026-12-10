class_name MawShape
extends CreatureShape
## Burrow maw: buried, only a low sand mound and a ring of twitching feelers show. EMERGE shakes the ground
## and splays the feelers; ATTACK erupts the huge round toothed mouth and lunges it at the victim in
## front; afterwards it stays half out (exposed, hittable) until it sinks back. Root origin is at ground
## level (hover 0).
## The body is a chain of segments from the buried base to the head; the mouth sits on the last one.
## One `rise` (0 buried .. 1 erupted) drives the pose: buried, the chain curls until the mouth looks
## straight up and the whole body sinks until the mouth is `hide_y` under the ground; erupted, it is the
## model's rest pose bent forward into the lunge.
## Model parts (assets/models/creatures/burrow_maw.glb, from tools/blender/maw_parts.py): a Skeleton3D
## with bones Seg0..Seg<N-1> (each the child of the previous, the last is the head), Mouth (child of the
## head, at the centre of the mouth opening, pointing out of it along -Z) and Feeler0.. (root -> tip), and
## a static Mound mesh. A model may instead give Seg0.., Mouth and Feeler0.. as plain nodes (origin on the
## joint, no rotation). Missing parts get stand-ins. The procedural placeholder is one segment (Tube,
## mouth up, rest = erupted) with Teeth as its mouth and the feelers on the mound.

const SAND := Color(0.62, 0.5, 0.36)
const HIDE := Color(0.4, 0.3, 0.26)
const FEELER := Color(0.82, 0.62, 0.52)
const GUMS := Color(0.55, 0.12, 0.16)
const TOOTH := Color(0.92, 0.88, 0.76)
const FEELERS: int = 9
const FEELER_RING: float = 0.85
const FEELER_LEN: float = 0.65
const MOUND_RADIUS: float = 1.4
const MOUND_Y: float = 0.05
const MOUTH_RADIUS: float = 1.0
const TUBE_LEN: float = 3.0
const TEETH: int = 12
const TOOTH_LEN: float = 0.6
const BANDS: int = 3
const BAND := Color(0.3, 0.2, 0.18)
## Placeholder: forward tilt of the erupted tube, mouth top height erupted / buried.
const ERUPT_TILT: float = 0.45
const RISE_ERUPT: float = 2.2
const RISE_HIDDEN: float = -0.6
## Rise (0 buried .. 1 erupted) per anim.
const RISE_TELL: float = 0.2
const RISE_EXPOSED: float = 0.6
const RISE_DEAD: float = 0.3
const RISE_RATE: float = 14.0
const SINK_RATE: float = 2.5
## Fraction of the lunge bend kept while lingering exposed.
const EXPOSED_LEAN: float = 0.5
const TELL_SHAKE: float = 0.06
const FEELER_SWAY: float = 0.25
const FEELER_SPLAY: float = 0.9
const FEELER_PHASE_STEP: float = 1.2
const GLOW_DAY: float = 0.25
const GLOW_NIGHT: float = 1.6
## Model: total pitch that turns the mouth from forward to straight up (shared by the segments), the
## mouth centre's depth when buried, the lunge (total forward bend), the slow writhing while out,
## feeler motion, and the mouth's gape (the tell) and bite (attack) scales.
const MODEL_CURL: float = PI * 0.5
## Share of the curl in the head joint (the rest is in the joint below it).
const HEAD_CURL: float = 0.7
const MODEL_HIDE_Y: float = -0.2
const MODEL_LUNGE: float = 0.3
const WRITHE_PITCH: float = 0.04
const WRITHE_YAW: float = 0.05
const WRITHE_RATE: float = 0.9
const MODEL_FEELER_SWAY: float = 0.18
const MODEL_FEELER_SPLAY: float = 0.35
const MODEL_GAPE: float = 1.12
const MODEL_BITE: float = 0.86
const PLACEHOLDER_BITE: float = 0.75
const BREATH: float = 0.02
const BREATH_RATE: float = 1.3

## Segments the animation rotates (base first); for a skinned model, stand-ins whose rotation is copied
## onto the bones.
var _segs: Array[Node3D] = []
## Each segment's joint (rest, shape-root space) and the mouth centre at rest.
var _pivots: Array[Vector3] = []
var _mouth_rest: Vector3 = Vector3.ZERO
var _mouth: Node3D
var _feelers: Array[Node3D] = []
var _mound: Node3D
var _mound_y: float = 0.0
var _rise: float = 0.0
var _splay: float = 0.0
## Body translation when buried (puts the mouth at `_hide_y` above the origin) and the current one.
var _hidden_offset: Vector3 = Vector3.ZERO
var _offset: Vector3 = Vector3.ZERO
var _seg0_rest: Vector3 = Vector3.ZERO
## Per-path tuning (placeholder vs model).
var _curl: float = 0.0
var _hide_y: float = RISE_HIDDEN
var _lunge: float = ERUPT_TILT
var _writhe: float = 0.0
var _feeler_sway: float = FEELER_SWAY
var _feeler_splay: float = FEELER_SPLAY
var _gape: float = 1.0
var _bite: float = PLACEHOLDER_BITE
## Skinned model: skeleton, and per stand-in its bone, the bone's local rest rotation and its global
## rest rotation (to turn a shape-space rotation into a bone-local one).
var _skel: Skeleton3D
var _skel_xf: Transform3D = Transform3D.IDENTITY
var _bound: Array[Node3D] = []
var _bone_ids: Array[int] = []
var _bone_rest: Array[Quaternion] = []
var _bone_global: Array[Quaternion] = []


func _bind_model() -> void:
	_mound = need("Mound")
	_mound_y = _mound.position.y
	_curl = MODEL_CURL
	_hide_y = MODEL_HIDE_Y
	_lunge = MODEL_LUNGE
	_writhe = 1.0
	_feeler_sway = MODEL_FEELER_SWAY
	_feeler_splay = MODEL_FEELER_SPLAY
	_gape = MODEL_GAPE
	_bite = MODEL_BITE
	var skels := model.root.find_children("*", "Skeleton3D", true, false)
	if not skels.is_empty() and (skels[0] as Skeleton3D).find_bone("Seg0") >= 0:
		_bind_skeleton(skels[0] as Skeleton3D)
	else:
		_bind_nodes()
	_finish_bind()


## Plain-node model (or one without the parts: stand-ins).
func _bind_nodes() -> void:
	_segs = model.parts("Seg")
	if _segs.is_empty():
		_segs.append(need("Seg0"))
	var acc := Vector3.ZERO
	for s in _segs:
		acc += s.position
		_pivots.append(acc)
	_mouth = need("Mouth", _segs.back())
	_mouth_rest = _pivots.back() + _mouth.position
	_feelers = model.parts("Feeler")
	for i in _feelers.size():
		_feelers[i].set_meta("phase", float(i) * FEELER_PHASE_STEP + phase)


func _bind_skeleton(skel: Skeleton3D) -> void:
	_skel = skel
	var n: Node = skel
	while n != null and n != model.root:
		_skel_xf = (n as Node3D).transform * _skel_xf
		n = n.get_parent()
	var i := 0
	while skel.find_bone("Seg%d" % i) >= 0:
		var seg := _bind_bone("Seg%d" % i)
		_segs.append(seg)
		_pivots.append(_skel_xf * skel.get_bone_global_rest(skel.find_bone("Seg%d" % i)).origin)
		i += 1
	_seg0_rest = skel.get_bone_rest(_bone_ids[0]).origin
	if skel.find_bone("Mouth") >= 0:
		_mouth = _bind_bone("Mouth")
		_mouth_rest = _skel_xf * skel.get_bone_global_rest(skel.find_bone("Mouth")).origin
	else:
		_mouth = need("Mouth")
		_mouth_rest = _pivots.back()
	var mouth_dir := _bone_axis("Mouth", Vector3.FORWARD)
	i = 0
	while skel.find_bone("Feeler%d" % i) >= 0:
		var f := _bind_bone("Feeler%d" % i)
		var b := skel.find_bone("Feeler%d" % i)
		var root_pos := _skel_xf * skel.get_bone_global_rest(b).origin
		var dir := _bone_axis("Feeler%d" % i, Vector3.UP)
		# Splay pushes the tip away from the mouth's axis; sway swings it across.
		var radial := (root_pos - _mouth_rest).slide(mouth_dir)
		var splay_axis := dir.cross(radial).normalized()
		if splay_axis.is_zero_approx():
			splay_axis = Vector3.RIGHT
		f.set_meta("splay_axis", splay_axis)
		f.set_meta("sway_axis", dir.cross(splay_axis).normalized())
		f.set_meta("phase", float(i) * FEELER_PHASE_STEP + phase)
		_feelers.append(f)
		i += 1


## A stand-in node for a bone (its rotation and scale are copied onto the bone every frame).
func _bind_bone(bone_name: String) -> Node3D:
	var b := _skel.find_bone(bone_name)
	var stand_in := need(bone_name)
	_bound.append(stand_in)
	_bone_ids.append(b)
	_bone_rest.append(_skel.get_bone_rest(b).basis.get_rotation_quaternion())
	_bone_global.append((_skel_xf.basis * _skel.get_bone_global_rest(b).basis).get_rotation_quaternion())
	return stand_in


## A bone's direction (root -> tip) at rest in shape space, or `fallback`.
func _bone_axis(bone_name: String, fallback: Vector3) -> Vector3:
	var b := _skel.find_bone(bone_name)
	if b < 0:
		return fallback
	return (_skel_xf.basis * _skel.get_bone_global_rest(b).basis).y.normalized()


func _build() -> void:
	_mound = mesh(root, cylinder(MOUND_RADIUS * 0.7, MOUND_RADIUS, 0.25, 10), mat(SAND), Vector3(0, MOUND_Y, 0))
	_mound_y = MOUND_Y
	var feeler_mat := mat(FEELER)
	for i in FEELERS:
		var a := TAU * float(i) / float(FEELERS)
		var fp := pivot(root, Vector3(cos(a) * FEELER_RING, 0.1, sin(a) * FEELER_RING))
		fp.rotation.y = -a
		mesh(fp, cylinder(0.008, 0.035, FEELER_LEN, 4), feeler_mat, Vector3(0, FEELER_LEN * 0.5, 0))
		fp.set_meta("phase", a * 1.7 + phase)
		_feelers.append(fp)
	# One segment, rest = erupted: the mouth's rim at RISE_ERUPT, the body hanging below it.
	var tube := pivot(root, Vector3(0, RISE_ERUPT, 0))
	tube.name = "Tube"
	_segs.append(tube)
	_pivots.append(tube.position)
	mesh(tube, cylinder(MOUTH_RADIUS, MOUTH_RADIUS * 1.15, TUBE_LEN, 12), mat(HIDE), Vector3(0, -TUBE_LEN * 0.5, 0))
	mesh(tube, cylinder(MOUTH_RADIUS * 0.85, MOUTH_RADIUS * 0.85, 0.05, 12), mat(GUMS), Vector3(0, 0.01, 0))
	var band_mat := mat(BAND)
	for i in BANDS:
		var band := TorusMesh.new()
		band.inner_radius = MOUTH_RADIUS * 0.98
		band.outer_radius = MOUTH_RADIUS * 1.18
		band.rings = 12
		band.ring_segments = 6
		mesh(tube, band, band_mat, Vector3(0, -0.35 - float(i) * 0.7, 0))
	_mouth = pivot(tube, Vector3.ZERO)
	_mouth.name = "Teeth"
	_mouth_rest = tube.position
	var tooth_mat := mat(TOOTH)
	for i in TEETH:
		var a := TAU * float(i) / float(TEETH)
		var tp := pivot(_mouth, Vector3(cos(a) * MOUTH_RADIUS * 0.88, 0.0, sin(a) * MOUTH_RADIUS * 0.88))
		tp.rotation.y = -a
		var tooth := mesh(tp, cylinder(0.0, 0.1, TOOTH_LEN, 4), tooth_mat, Vector3(-TOOTH_LEN * 0.25, TOOTH_LEN * 0.4, 0))
		tooth.rotation.z = 0.6
	_finish_bind()


## Common to the model and the placeholder: rest rotations of the feelers, the buried offset.
func _finish_bind() -> void:
	if _skel == null:
		_seg0_rest = _segs[0].position
	for f in _feelers:
		f.set_meta("rest", f.quaternion)
		if not f.has_meta("splay_axis"):
			# Placeholder feelers: local +X points away from the centre, so splay is about local Z.
			f.set_meta("splay_axis", f.quaternion * Vector3.BACK)
			f.set_meta("sway_axis", f.quaternion * Vector3.RIGHT)
	_pose(0.0, 0.0, 0.0, 0.0)
	_hidden_offset = Vector3(0.0, _hide_y, 0.0) - _chain_mouth(Vector3.ZERO)
	_rise = 0.0
	_offset = _hidden_offset
	_apply_offset()
	_sync_bones()


func animate(t: float, anim: int, night: float, flash: float, death: float, delta: float) -> void:
	var target := RISE_EXPOSED
	var rate := SINK_RATE
	var lean := EXPOSED_LEAN
	var mouth_scale := 1.0 + sin(t * BREATH_RATE + phase) * BREATH
	match anim:
		CreatureAI.Anim.HIDDEN:
			target = 0.0
		CreatureAI.Anim.EMERGE:
			target = RISE_TELL
			rate = RISE_RATE
			mouth_scale = _gape
		CreatureAI.Anim.ATTACK:
			target = 1.0
			rate = RISE_RATE
			lean = 1.0
			# The teeth fold in as it bites.
			mouth_scale = _bite
		CreatureAI.Anim.DEAD:
			target = RISE_DEAD
	_rise = smooth(_rise, target, rate, delta)
	_pose(_rise, lean, t, _writhe)
	var tell := anim == CreatureAI.Anim.EMERGE
	var shake := Vector3(sin(t * 47.0), 0.0, cos(t * 41.0)) * TELL_SHAKE if tell else Vector3.ZERO
	_offset = _hidden_offset * (1.0 - _rise) + shake
	_apply_offset()
	_mound.position.y = _mound_y + (sin(t * 53.0) * TELL_SHAKE if tell else 0.0)
	_mouth.scale = Vector3.ONE * mouth_scale
	_splay = smooth(_splay, 0.0 if anim == CreatureAI.Anim.HIDDEN else _feeler_splay, RISE_RATE * 0.5, delta)
	for fp in _feelers:
		var ph: float = fp.get_meta("phase")
		var rest: Quaternion = fp.get_meta("rest")
		var splay_axis: Vector3 = fp.get_meta("splay_axis")
		var sway_axis: Vector3 = fp.get_meta("sway_axis")
		var q_splay := Quaternion(splay_axis, sin(t * 2.4 + ph) * _feeler_sway + _splay)
		var q_sway := Quaternion(sway_axis, cos(t * 1.9 + ph) * _feeler_sway)
		fp.quaternion = q_sway * q_splay * rest
	_sync_bones()
	model_glow(night, GLOW_DAY, GLOW_NIGHT)
	flash_bodies(flash)
	if death > 0.0:
		root.scale = Vector3.ONE * maxf(0.05, 1.0 - death)


## Segment rotations for a rise (0 buried, curled mouth-up .. 1 erupted), lean (fraction of the lunge),
## and writhing (0..1).
func _pose(rise: float, lean: float, t: float, writhe: float) -> void:
	var n := _segs.size()
	for i in n:
		# The curl is in the neck (the head, and the segment below it for the rest), so the mouth ends
		# up over the base and the body sinks straight down.
		var curl := _curl * (HEAD_CURL if i == n - 1 else (1.0 - HEAD_CURL if i == n - 2 else 0.0))
		if n == 1:
			curl = _curl
		var w := sin(t * WRITHE_RATE + float(i) * 0.8 + phase) * writhe * rise
		var pitch := lerpf(curl, -_lunge * lean / float(n), rise) + w * WRITHE_PITCH
		var yaw := cos(t * WRITHE_RATE * 0.7 + float(i) * 1.1 + phase) * writhe * rise * WRITHE_YAW
		_segs[i].quaternion = Quaternion(Vector3.UP, yaw) * Quaternion(Vector3.RIGHT, pitch)


## Mouth centre (shape space) for the current segment rotations plus a body offset.
func _chain_mouth(offset: Vector3) -> Vector3:
	var xf := Transform3D.IDENTITY
	for i in _segs.size():
		var b := Basis(_segs[i].quaternion)
		xf = xf * Transform3D(b, _pivots[i] - b * _pivots[i])
	return offset + xf * _mouth_rest


func _apply_offset() -> void:
	if _skel == null:
		_segs[0].position = _seg0_rest + _offset
	else:
		_skel.set_bone_pose_position(_bone_ids[0], _seg0_rest + _skel_xf.basis.inverse() * _offset)


## Skinned model: copies the stand-ins' shape-space rotations (and scales) onto their bones.
func _sync_bones() -> void:
	if _skel == null:
		return
	for i in _bound.size():
		var g := _bone_global[i]
		_skel.set_bone_pose_rotation(_bone_ids[i], _bone_rest[i] * (g.inverse() * _bound[i].quaternion * g))
		_skel.set_bone_pose_scale(_bone_ids[i], _bound[i].scale)


## Height of the mouth's centre above the ground (tests).
func get_rise() -> float:
	return _chain_mouth(_offset).y
