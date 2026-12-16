class_name MantisShape
extends CreatureShape
## Spire mantis: a pale stone ambush predator with a horned head (faint red eye slits), a rock-plated
## abdomen, four spider legs and two serrated scythe forearms. Root origin is the body centre
## (hover = half its standing height).
## Disguise: while HIDDEN only a real badlands rock spire is drawn (the flora rock spire mesh, at the size
## of the smallest real spires, drawn with the environment's own rock spire material when it has one, see
## `use_environment`), the creature model is hidden. Leaving HIDDEN bursts the spire: a few rock chunks and
## a dust puff fall away and the model rises from its crouch, scythes up, into its strike. Back in HIDDEN it
## crouches, and once settled the spire returns in a little dust. Everything derives from the replicated
## anim, so every peer (and a late joiner) sees the same thing.
## Model parts (assets/models/creatures/spire_mantis.glb, cut from a generated mesh by
## tools/blender/mantis_parts.py): Body (thorax and dorsal plate) with children Head (neck pivot), Abdomen
## (waist pivot), Arm0/Arm1 (shoulder pivots; side from x) each with a child Arm<i>_Blade (elbow pivot: the
## scythe forearm), Leg0..3 (hip pivots; side from x, front when z < 0) each with a child Leg<i>_Lower
## (knee pivot) holding the empty Leg<i>_Foot (foot contact point). The legs are posed by two-bone IK so
## the feet stay planted while the body crouches, rises and collapses.

const STONE := Color(0.76, 0.71, 0.63)
const STONE_DARK := Color(0.6, 0.55, 0.48)
const EYE := Color(1.0, 0.2, 0.1)
const BLADE := Color(0.5, 0.46, 0.4)
## Model contract: the ground is HALF_HEIGHT below the root (params.hover).
const HALF_HEIGHT: float = 1.6

## --- Disguise --------------------------------------------------------------------------------------
## The badlands rock spire flora model and the variant drawn (V2, the slimmest; ~5 m tall at scale 1).
const SPIRE_MODEL := "res://assets/models/flora/rock_spire.glb"
const SPIRE_FLORA_ID := "rock_spire"
const SPIRE_VARIANT: int = 2
## Scale range of the disguise: the smallest real spires (environment_config rock_spire scale_range
## 0.7 .. 1.4), and how far it sinks into the ground per unit of scale (its FloraSpec sink).
const SPIRE_SCALE := Vector2(0.7, 0.8)
const SPIRE_SINK: float = 0.06
## Fallback rock spire material (no environment: tests, previews): the flora shader's stone settings.
const FLORA_SHADER := "res://game/environment/shaders/flora.gdshader"
const SPIRE_HUE_VARIATION: float = 0.1
## Below this unfold a hiding mantis has settled and the spire returns.
const SETTLE_SWAP: float = 0.08

## --- Burst ---------------------------------------------------------------------------------------------
const CHUNKS: int = 6
const CHUNK_RADIUS := Vector2(0.18, 0.32)
const CHUNK_LUMPINESS: float = 0.4
## Chunks start on the spire between these heights (m above the ground), fly out at these speeds.
const CHUNK_HEIGHT := Vector2(0.4, 2.8)
const CHUNK_SPEED := Vector2(2.0, 4.5)
const CHUNK_UP := Vector2(1.0, 3.5)
const CHUNK_SPIN: float = 7.0
const CHUNK_GRAVITY: float = 14.0
## Seconds a chunk lasts; it sinks into the ground over the last CHUNK_SINK_TIME.
const CHUNK_LIFE: float = 2.2
const CHUNK_SINK_TIME: float = 0.6
## Chunk tint relative to the spire's average colour (bottom, top).
const CHUNK_DARKEN: float = 0.25
const CHUNK_LIGHTEN: float = 0.1
const DUST_AMOUNT: int = 22
const SETTLE_DUST_AMOUNT: int = 10
const DUST_LIFE: float = 1.4
const DUST_SIZE: float = 1.1
const DUST_SPEED: float = 2.2
const DUST_RADIUS: float = 0.9
const DUST_COLOR := Color(0.72, 0.64, 0.54, 0.55)

## --- Pose ----------------------------------------------------------------------------------------------
const UNFOLD_RATE: float = 7.0
const SETTLE_RATE: float = 3.5
const RAISE_RATE: float = 6.0
const STRIKE_RATE: float = 22.0
## Crouched (hiding / bursting): the body this low, the abdomen tucked, the head down.
const CROUCH_DROP: float = 0.65
const CROUCH_ABDOMEN: float = -0.25
const CROUCH_HEAD: float = -0.3
## Scythes (radians about x; + raises the forward-pointing part): folded under the chest, threat-raised,
## the slash. Blades: + opens the scythe forward/up, - folds it back against the upper arm.
const ARM_FOLDED: float = -0.55
const ARM_IDLE: float = 0.15
const ARM_RAISED: float = 0.85
const ARM_STRIKE: float = -0.55
const BLADE_FOLDED: float = -0.6
const BLADE_IDLE: float = 0.0
const BLADE_RAISED: float = 0.45
const BLADE_STRIKE: float = 0.9
## Raised arms open out a little sideways so the scythes frame the head.
const ARM_SPREAD: float = 0.15
const ARM_SWAY: float = 0.05
const HEAD_LOOK: float = 0.35
const HEAD_RAISED: float = 0.12
const ABDOMEN_BREATH: float = 0.03
## Gait: radians of leg cycle per second, stride and lift (m), body bob.
const WALK_SPEED: float = 6.0
const RUN_SPEED: float = 10.0
const STRIDE: float = 0.35
const LIFT: float = 0.3
const BODY_BOB: float = 0.06
## Leg IK: keep the reach just short of straight; smallest reach above |upper - lower|.
const IK_REACH: float = 0.995
const IK_EPS: float = 0.02
## Death: the body drops onto its belly while the feet slide out; scythes and head go limp.
const DEATH_DROP: float = 0.8
const DEATH_SPLAY: float = 0.55
const DEATH_ARM: float = -0.35
const DEATH_BLADE: float = -0.8
const DEATH_HEAD: float = -0.45
const DEATH_ABDOMEN: float = -0.15
const EYE_ENERGY: float = 3.0

## --- Placeholder (no model) ---------------------------------------------------------------------------
const PH_HIP_Y: float = 0.0
const PH_HIPS: Array[Vector2] = [Vector2(-0.6, -0.4), Vector2(0.6, -0.4), Vector2(-0.6, 0.6), Vector2(0.6, 0.6)]
const PH_KNEE := Vector3(0.45, 0.3, 0.0)
const PH_FOOT := Vector3(0.55, -1.9, 0.0)
const PH_SHOULDER := Vector3(0.45, 0.4, -0.6)
const PH_UPPER_ARM := Vector3(0.0, 0.3, -0.75)
const PH_SCYTHE: float = 1.0

var _body: Node3D
var _head: Node3D
var _abdomen: Node3D
var _arms: Array[Node3D] = []
var _blades: Array[Node3D] = []
var _legs: Array[Node3D] = []
var _lowers: Array[Node3D] = []
## Per leg: {hip, foot (rest, Body space), a, b, c0, n, dir0, phase, side}
var _ik: Array[Dictionary] = []
var _eye_mat: StandardMaterial3D
var _spire: MeshInstance3D
var _chunk_mat: StandardMaterial3D
var _chunks: Array[Dictionary] = []
var _dust: Array[CPUParticles3D] = []
var _unfold: float = 0.0
var _raise: float = 0.0
var _strike: float = 0.0
var _disguised: bool = true
var _started: bool = false
var _body_rest := Vector3.ZERO


func _bind_model() -> void:
	_body = need("Body")
	_head = need("Head", _body)
	_abdomen = need("Abdomen", _body)
	_arms = model.parts("Arm")
	for i in _arms.size():
		_arms[i].set_meta("side", signf(_arms[i].position.x))
		_blades.append(need("Arm%d_Blade" % i, _arms[i]))
	_legs = model.parts("Leg")
	for i in _legs.size():
		var lower := need("Leg%d_Lower" % i, _legs[i])
		var foot := need("Leg%d_Foot" % i, lower)
		_lowers.append(lower)
		_add_ik(_legs[i], lower, foot)
	_build_disguise()


func _build() -> void:
	var stone := mat(STONE)
	var dark := mat(STONE_DARK)
	_body = pivot(root, Vector3.ZERO)
	mesh(_body, sphere(0.55, 10), stone).scale = Vector3(1.0, 0.8, 1.4)
	_abdomen = pivot(_body, Vector3(0, 0.1, 0.6))
	mesh(_abdomen, sphere(0.6, 10), dark, Vector3(0, 0.2, 0.7)).scale = Vector3(1.0, 0.9, 1.6)
	_head = pivot(_body, Vector3(0, 0.5, -0.7))
	mesh(_head, box(Vector3(0.4, 0.35, 0.55)), stone, Vector3(0, 0.1, -0.2))
	_eye_mat = mat(EYE, true, 0.0)
	for side in [-1.0, 1.0]:
		mesh(_head, sphere(0.05, 6), _eye_mat, Vector3(side * 0.13, 0.15, -0.45))
	var blade_mat := mat(BLADE)
	for side in [-1.0, 1.0]:
		var shoulder := pivot(_body, Vector3(side * PH_SHOULDER.x, PH_SHOULDER.y, PH_SHOULDER.z))
		shoulder.set_meta("side", side)
		var upper := mesh(shoulder, box(Vector3(0.14, 0.14, PH_UPPER_ARM.length())), stone, PH_UPPER_ARM * 0.5)
		upper.rotation.x = atan2(PH_UPPER_ARM.y, -PH_UPPER_ARM.z)
		var elbow := pivot(shoulder, PH_UPPER_ARM)
		mesh(elbow, box(Vector3(0.06, PH_SCYTHE, 0.22)), blade_mat, Vector3(0, -PH_SCYTHE * 0.5, -0.15))
		_arms.append(shoulder)
		_blades.append(elbow)
	for hp in PH_HIPS:
		var side := signf(hp.x)
		var lp := pivot(_body, Vector3(hp.x, PH_HIP_Y, hp.y))
		var knee_off := Vector3(side * PH_KNEE.x, PH_KNEE.y, PH_KNEE.z)
		var foot_off := Vector3(side * PH_FOOT.x, PH_FOOT.y, PH_FOOT.z)
		_limb(lp, knee_off, stone)
		var kp := pivot(lp, knee_off)
		_limb(kp, foot_off, stone)
		var fp := pivot(kp, foot_off)
		_lowers.append(kp)
		_legs.append(lp)
		_add_ik(lp, kp, fp)
	_build_disguise()


## A placeholder limb segment from `parent`'s origin along `offset`.
func _limb(parent: Node3D, offset: Vector3, material: Material) -> void:
	var seg := mesh(parent, cylinder(0.05, 0.07, offset.length(), 5), material, offset * 0.5)
	seg.basis = Basis(Quaternion(Vector3.UP, offset.normalized()))


func _add_ik(leg: Node3D, lower: Node3D, foot: Node3D) -> void:
	var hip := leg.position
	var knee := hip + lower.position
	var tip := knee + foot.position
	var u := knee - hip
	var v := tip - knee
	var n := u.cross(v)
	n = n.normalized() if n.length() > IK_EPS * IK_EPS else Vector3.RIGHT
	var side := signf(hip.x)
	var front := hip.z < 0.0
	leg.set_meta("side", side)
	leg.set_meta("front", front)
	_ik.append({"hip": hip, "foot": tip, "a": u.length(), "b": v.length(), "c0": (tip - hip).length(),
		"n": n, "dir0": (tip - hip).normalized(),
		# Diagonal pairs step together (front left with hind right).
		"phase": 0.0 if front == (side < 0.0) else PI})


## The environment the creature lives in (client visuals): the disguise draws with its rock spire material.
func use_environment(env: Node) -> void:
	if _spire == null or env == null or not env.has_method("get_flora_material"):
		return
	var m: Material = env.call("get_flora_material", SPIRE_FLORA_ID)
	if m != null:
		_spire.material_override = m


func _build_disguise() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(phase * 7919.0) + 11
	var meshes := FloraScatter.load_model_meshes(SPIRE_MODEL)
	var m: Mesh = meshes[mini(SPIRE_VARIANT, meshes.size() - 1)] if not meshes.is_empty() else cylinder(0.12, 0.55, 3.5, 7)
	_spire = MeshInstance3D.new()
	_spire.name = "Spire"
	_spire.mesh = m
	var fallback := ShaderMaterial.new()
	fallback.shader = load(FLORA_SHADER) as Shader
	fallback.set_shader_parameter("sway", 0.0)
	fallback.set_shader_parameter("glow_energy", 0.0)
	fallback.set_shader_parameter("hue_variation", SPIRE_HUE_VARIATION)
	_spire.material_override = fallback
	_spire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var s := rng.randf_range(SPIRE_SCALE.x, SPIRE_SCALE.y)
	_spire.scale = Vector3.ONE * s
	_spire.rotation.y = rng.randf() * TAU
	_spire.position = Vector3(0, -HALF_HEIGHT - SPIRE_SINK * s, 0)
	root.add_child(_spire)
	var avg := _average_color(m)
	_chunk_mat = StandardMaterial3D.new()
	_chunk_mat.vertex_color_use_as_albedo = true
	_chunk_mat.vertex_color_is_srgb = true
	_chunk_mat.roughness = 0.9
	for i in CHUNKS:
		var pm := ProcMeshes.rock(int(phase * 1000.0) + i, rng.randf_range(CHUNK_RADIUS.x, CHUNK_RADIUS.y),
				CHUNK_LUMPINESS, avg.darkened(CHUNK_DARKEN), avg.lightened(CHUNK_LIGHTEN))
		var mi := MeshInstance3D.new()
		mi.name = "Chunk%d" % i
		mi.mesh = pm.to_mesh()
		mi.material_override = _chunk_mat
		mi.top_level = true
		mi.visible = false
		root.add_child(mi)
		_chunks.append({"node": mi, "vel": Vector3.ZERO, "spin": Vector3.ZERO, "age": CHUNK_LIFE})
	for amount in [DUST_AMOUNT, SETTLE_DUST_AMOUNT]:
		_dust.append(_make_dust(amount))
	_set_disguised(true)


## Average vertex colour of a mesh (the rock spire's sandstone), for the burst chunks.
static func _average_color(m: Mesh) -> Color:
	var sum := Vector3.ZERO
	var n := 0
	for s in m.get_surface_count():
		var arrays := m.surface_get_arrays(s)
		var cols: Variant = arrays[Mesh.ARRAY_COLOR]
		if cols is PackedColorArray:
			for c: Color in cols:
				sum += Vector3(c.r, c.g, c.b)
				n += 1
	if n == 0:
		return STONE
	sum /= float(n)
	return Color(sum.x, sum.y, sum.z)


func _make_dust(amount: int) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = "Dust%d" % amount
	p.emitting = false
	p.one_shot = true
	p.amount = amount
	p.lifetime = DUST_LIFE
	p.explosiveness = 0.9
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = DUST_RADIUS
	p.direction = Vector3.UP
	p.spread = 80.0
	p.initial_velocity_min = DUST_SPEED * 0.4
	p.initial_velocity_max = DUST_SPEED
	p.gravity = Vector3(0, -1.0, 0)
	p.damping_min = 1.5
	p.damping_max = 2.5
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.4))
	grow.add_point(Vector2(1.0, 1.0))
	p.scale_amount_curve = grow
	var fade := Gradient.new()
	fade.set_color(0, DUST_COLOR)
	fade.set_color(1, Color(DUST_COLOR, 0.0))
	p.color_ramp = fade
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * DUST_SIZE
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _dust_texture()
	quad.material = m
	p.mesh = quad
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.position = Vector3(0, -HALF_HEIGHT + DUST_RADIUS * 0.5, 0)
	root.add_child(p)
	return p


static var _dust_tex: GradientTexture2D


## A soft round puff (shared).
static func _dust_texture() -> GradientTexture2D:
	if _dust_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color.WHITE)
		g.set_color(1, Color(1, 1, 1, 0))
		_dust_tex = GradientTexture2D.new()
		_dust_tex.gradient = g
		_dust_tex.fill = GradientTexture2D.FILL_RADIAL
		_dust_tex.fill_from = Vector2(0.5, 0.5)
		_dust_tex.fill_to = Vector2(1.0, 0.5)
	return _dust_tex


func _set_disguised(on: bool) -> void:
	_disguised = on
	_spire.visible = on
	if on:
		# Folded up inside the rock: the burst starts from the crouch.
		_unfold = 0.0
		for i in _arms.size():
			_arms[i].rotation = Vector3(ARM_FOLDED, 0.0, 0.0)
			_blades[i].rotation = Vector3(BLADE_FOLDED, 0.0, 0.0)
	if model != null:
		model.root.visible = not on
	else:
		_body.visible = not on


func _burst() -> void:
	_set_disguised(false)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(phase * 3571.0)
	var origin := _ground_point()
	for c: Dictionary in _chunks:
		var a := rng.randf() * TAU
		var out := Vector3(cos(a), 0.0, sin(a))
		var node: MeshInstance3D = c["node"]
		node.visible = true
		node.scale = Vector3.ONE
		node.global_transform = Transform3D(Basis.from_euler(Vector3(rng.randf(), rng.randf(), rng.randf()) * TAU),
				origin + out * DUST_RADIUS * 0.5 + Vector3.UP * rng.randf_range(CHUNK_HEIGHT.x, CHUNK_HEIGHT.y)) \
				if root.is_inside_tree() else Transform3D(Basis.IDENTITY, Vector3.UP * CHUNK_HEIGHT.x)
		c["vel"] = out * rng.randf_range(CHUNK_SPEED.x, CHUNK_SPEED.y) + Vector3.UP * rng.randf_range(CHUNK_UP.x, CHUNK_UP.y)
		c["spin"] = Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * CHUNK_SPIN
		c["age"] = 0.0
		c["floor"] = origin.y
	_puff(_dust[0])


func _puff(p: CPUParticles3D) -> void:
	p.restart()
	p.emitting = true


## The creature's ground point in world space (local when not in a tree).
func _ground_point() -> Vector3:
	var local := Vector3(0, -HALF_HEIGHT, 0)
	return root.to_global(local) if root.is_inside_tree() else local


func _update_chunks(delta: float) -> void:
	for c: Dictionary in _chunks:
		var age: float = c["age"]
		if age >= CHUNK_LIFE:
			continue
		var node: MeshInstance3D = c["node"]
		age += delta
		c["age"] = age
		if age >= CHUNK_LIFE:
			node.visible = false
			continue
		var vel: Vector3 = c["vel"]
		vel.y -= CHUNK_GRAVITY * delta
		var pos := node.position + vel * delta
		var floor_y: float = c.get("floor", 0.0)
		if pos.y < floor_y and vel.y < 0.0:
			pos.y = floor_y
			vel = Vector3.ZERO
			c["spin"] = Vector3.ZERO
		c["vel"] = vel
		var sink := clampf((age - (CHUNK_LIFE - CHUNK_SINK_TIME)) / CHUNK_SINK_TIME, 0.0, 1.0)
		node.position = pos
		node.rotation += (c["spin"] as Vector3) * delta
		node.scale = Vector3.ONE * (1.0 - sink)


func animate(t: float, anim: int, night: float, flash: float, death: float, delta: float) -> void:
	var hidden := anim == CreatureAI.Anim.HIDDEN and death <= 0.0
	if not _started:
		# A late joiner (or a fresh spawn) sees the current state, without a burst.
		_started = true
		_unfold = 0.0 if hidden else 1.0
		_set_disguised(hidden)
	if hidden:
		_unfold = smooth(_unfold, 0.0, SETTLE_RATE, delta)
		if not _disguised and _unfold < SETTLE_SWAP:
			_set_disguised(true)
			_puff(_dust[1])
	else:
		if _disguised:
			_burst()
		_unfold = smooth(_unfold, 1.0, UNFOLD_RATE, delta)
	_update_chunks(delta)
	if _disguised:
		return
	var threat := anim == CreatureAI.Anim.EMERGE or anim == CreatureAI.Anim.RUN or anim == CreatureAI.Anim.ATTACK
	_raise = smooth(_raise, 1.0 if threat else 0.0, RAISE_RATE, delta)
	_strike = smooth(_strike, 1.0 if anim == CreatureAI.Anim.ATTACK else 0.0, STRIKE_RATE, delta)
	var dead := smoothstep(0.0, DEATH_COLLAPSE_END, death)
	var crouch := 1.0 - _unfold
	# Scythes: folded while crouched, idle or raised, the slash, limp in death.
	var arm := lerpf(lerpf(ARM_FOLDED, lerpf(ARM_IDLE, ARM_RAISED, _raise), _unfold), ARM_STRIKE, _strike)
	var blade := lerpf(lerpf(BLADE_FOLDED, lerpf(BLADE_IDLE, BLADE_RAISED, _raise), _unfold), BLADE_STRIKE, _strike)
	arm = lerpf(arm, DEATH_ARM, dead)
	blade = lerpf(blade, DEATH_BLADE, dead)
	for i in _arms.size():
		var side: float = _arms[i].get_meta("side")
		_arms[i].rotation = Vector3(arm + sin(t * 2.6 + float(i)) * ARM_SWAY * _unfold * (1.0 - dead),
				0.0, side * ARM_SPREAD * _raise * (1.0 - dead))
		_blades[i].rotation.x = blade
	_head.rotation = Vector3(lerpf(lerpf(CROUCH_HEAD * crouch, HEAD_RAISED, _raise * _unfold), DEATH_HEAD, dead),
			sin(t * 0.6 + phase) * HEAD_LOOK * _unfold * (1.0 - dead), 0.0)
	_abdomen.rotation.x = lerpf(CROUCH_ABDOMEN * crouch + sin(t * 1.3 + phase) * ABDOMEN_BREATH, DEATH_ABDOMEN, dead)
	# Body height; the legs follow by IK so the feet stay on the ground.
	var running := anim == CreatureAI.Anim.RUN
	var walking := running or anim == CreatureAI.Anim.WALK
	var cycle := t * (RUN_SPEED if running else WALK_SPEED)
	var gait := (1.0 if walking else 0.0) * _unfold * (1.0 - dead)
	_body.position = _body_rest + Vector3.DOWN * (CROUCH_DROP * crouch + DEATH_DROP * dead) \
			+ Vector3.UP * absf(sin(cycle)) * BODY_BOB * gait
	for i in _legs.size():
		var ik: Dictionary = _ik[i]
		var ph: float = ik["phase"]
		var foot: Vector3 = ik["foot"]
		var s := sin(cycle + ph)
		var step := Vector3(0.0, maxf(0.0, s) * LIFT, cos(cycle + ph) * STRIDE) * gait
		var splay := Vector3(signf(foot.x), 0.0, 0.0) * DEATH_SPLAY * dead
		_solve_leg(i, _body.transform.affine_inverse() * (foot + step + splay))
	var eyes := EYE_ENERGY * _unfold * (1.0 + night) * (1.0 - dead)
	if model != null:
		model.set_glow(1.0, eyes)
	else:
		_eye_mat.emission_energy_multiplier = eyes
	flash_bodies(flash)
	_sink(death)


## Two-bone IK: rotate the hip so the foot lands on `target` (Body space) with the knee bending in the
## leg's rest plane.
func _solve_leg(i: int, target: Vector3) -> void:
	var ik: Dictionary = _ik[i]
	var a: float = ik["a"]
	var b: float = ik["b"]
	var c0: float = ik["c0"]
	var n: Vector3 = ik["n"]
	var d: Vector3 = target - (ik["hip"] as Vector3)
	if d.length() < IK_EPS:
		return
	var c := clampf(d.length(), absf(a - b) + IK_EPS, (a + b) * IK_REACH)
	var hip_turn := _angle(a, c, b) - _angle(a, c0, b)
	var knee_turn := _angle(a, b, c) - _angle(a, b, c0)
	var swing := Quaternion(ik["dir0"] as Vector3, d.normalized())
	_legs[i].basis = Basis(swing) * Basis(n, -hip_turn)
	_lowers[i].basis = Basis(n, -knee_turn)


## Triangle angle between sides x and y (opposite `opp`).
static func _angle(x: float, y: float, opp: float) -> float:
	return acos(clampf((x * x + y * y - opp * opp) / (2.0 * x * y), -1.0, 1.0))


## After the collapse it lies still, then sinks out of sight (the root's own height stays put).
func _sink(death: float) -> void:
	if death <= 0.0:
		_alive_y = root.position.y
		return
	var sink := smoothstep(DEATH_SINK_START, 1.0, death)
	root.position.y = _alive_y - DEATH_SINK_DEPTH * sink
	root.scale = Vector3.ONE * lerpf(1.0, DEATH_MIN_SCALE, sink)


## 0 crouched (a rock) .. 1 standing (tests).
func get_unfold() -> float:
	return _unfold


## Current scythe arm angle (tests).
func get_arm_angle() -> float:
	return _arms[0].rotation.x if not _arms.is_empty() else 0.0


## True while only the rock spire is drawn (tests).
func is_disguised() -> bool:
	return _disguised


## The disguise rock spire (tests).
func get_spire() -> MeshInstance3D:
	return _spire


## Rock chunks currently flying or settling after a burst (tests).
func get_live_chunks() -> int:
	var n := 0
	for c: Dictionary in _chunks:
		if float(c["age"]) < CHUNK_LIFE:
			n += 1
	return n


## Where foot `i` is in model space (tests: feet stay planted).
func get_foot_position(i: int) -> Vector3:
	var lower := _lowers[i]
	var foot: Node3D = lower.get_child(lower.get_child_count() - 1) if model == null else model.part("Leg%d_Foot" % i)
	var xf := _body.transform * _legs[i].transform * lower.transform
	return xf * foot.position


## The rest position of foot `i` (tests).
func get_foot_rest(i: int) -> Vector3:
	return _ik[i]["foot"]


static func clear_cache() -> void:
	_dust_tex = null
