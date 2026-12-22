class_name MountainRange
extends Node3D
## The mountains outside the playable square: a look only, without collision, shadows or per-frame work.
##
## The shapes were eroded offline (tools/terrain/backdrop_range.py): one range per biome character. Every side
## of the map takes the character of the biome that borders it, each world turns and mirrors the ring its own
## way, and the inner edge is bent to meet the raised map edge, whatever terrain version made it.
## The ring is split into sectors for frustum culling; faces nobody inside the map can ever see are left out.

const HEIGHTS: Image = preload("res://assets/textures/terrain/range_heights.png")
const DETAIL: Texture2D = preload("res://assets/textures/terrain/range_detail.png")
const SHADER: Shader = preload("res://game/environment/shaders/mountain_range.gdshader")

## Layout of the baked ring; the same numbers as in backdrop_range.py.
const COLUMNS: int = 544
const ROWS: int = 44
const STRIPS: int = 4
const OUTER_RADIUS: float = 1080.0
const REACH_POWER: float = 1.6
const MAX_HEIGHT: float = 400.0

const SECTORS: int = 8
## How far (m) behind the map edge the ground has eased from the edge's own height into the range.
const JOIN: float = 75.0
## The first row stands this far inside the edge and this far under it, so no gap can show.
const TUCK := Vector2(1.5, 1.2)
## How decided a biome's character is: weights are raised to this power.
const CHARACTER: float = 3.0
## Highest and lowest a camera inside the map can be, for leaving out faces turned away from all of it.
const EYE_LEVELS := Vector2(-30.0, 170.0)
## Mean edge height (m) from which the front range is lifted, over how many columns either way it is
## averaged, the most it may grow (share), and where (m out) the lift ends.
const LIFT_FROM: float = 58.0
const LIFT_SPAN: int = 9
const MAX_LIFT: float = 0.6
## An edge this much (m) above the range counts as tall.
const TALL_EDGE: float = 50.0
const LIFT_FADE := Vector2(70.0, 170.0)
const SEED_SALT: int = 7919

var material: ShaderMaterial
var triangles: int = 0


func build(env: GameEnvironment, heights: PackedFloat32Array, noise: Texture2D) -> void:
	name = "MountainRange"
	material = ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("detail_noise", noise)
	material.set_shader_parameter("range_detail", DETAIL)
	var ring := shape(env, heights)
	var positions: PackedVector3Array = ring[0]
	var normals := _normals(positions)
	for s in SECTORS:
		_add_sector(s, positions, normals, ring[1], ring[2], ring[3], env.get_world_size() * 0.5)


## The ring's vertices, COLUMNS + 1 per row (the last repeats the first), with biome weights, UV and UV2.
static func shape(env: GameEnvironment, heights: PackedFloat32Array) -> Array:
	var baked := HEIGHTS.get_data()
	var half := env.get_world_size() * 0.5
	var turn := posmod(hash([env.world_seed, SEED_SALT]), 8)
	var mirror := turn >= 4
	@warning_ignore("integer_division")
	var shift := (turn % 4) * COLUMNS / 4
	var width := COLUMNS + 1
	var count := width * ROWS
	var positions := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	positions.resize(count)
	colors.resize(count)
	uvs.resize(count)
	uv2s.resize(count)
	var reach := PackedFloat32Array()
	for r in ROWS:
		reach.append(pow(float(r) / (ROWS - 1), REACH_POWER))
	var flip := -1.0 if mirror else 1.0
	var lift := _front_lift(env, heights, half)
	for c in width:
		var a := TAU * float(c) / COLUMNS
		var dir := Vector2(sin(a), cos(a))
		var r0 := half / maxf(absf(dir.x), absf(dir.y))
		var foot := dir * (r0 - TUCK.x)
		var edge := ground(env, heights, foot.x, foot.y)
		var lip := ground(env, heights, dir.x * r0, dir.y * r0)
		var blend := env.get_biome_weights(foot.x, foot.y)
		var w := Vector4(pow(blend.x, CHARACTER), pow(blend.y, CHARACTER), pow(blend.z, CHARACTER), pow(blend.w, CHARACTER))
		w /= maxf(w.x + w.y + w.z + w.w, 0.0001)
		var soft := env.get_biome_blend(foot.x, foot.y)
		var bc := posmod((-c if mirror else c) + shift, COLUMNS)
		var u := (float(-c if mirror else c) + shift) / COLUMNS
		var gap := 0.0
		var pile := 0.0
		for r in ROWS:
			var h := 0.0
			for k in STRIPS:
				if w[k] > 0.01:
					var at := ((k * ROWS + r) * COLUMNS + bc) * 3
					h += w[k] * float(baked[at] << 8 | baked[at + 1])
			h *= MAX_HEIGHT / 65535.0
			var out := (OUTER_RADIUS - r0) * reach[r]
			var i := r * width + c
			if r == 0:
				gap = lip - h
				pile = clampf(gap / TALL_EDGE, 0.0, 0.8)
				positions[i] = Vector3(foot.x, edge - TUCK.y, foot.y)
			else:
				var p := dir * (r0 + out)
				h += lift[c % COLUMNS] * h * (1.0 - smoothstep(LIFT_FADE.x, LIFT_FADE.y, out))
				# Where the edge is already higher than the range, it slopes back instead of piling up.
				var still := 1.0 - smoothstep(0.0, JOIN, out)
				positions[i] = Vector3(p.x, h + (gap - (h - lip + gap) * pile) * still, p.y)
			# Coloured like the terrain where they meet, decided farther out.
			var tint := soft.lerp(w, smoothstep(0.0, JOIN, out))
			colors[i] = Color(tint.x, tint.y, tint.z, tint.w)
			uvs[i] = Vector2(u, float(r) / (ROWS - 1))
			uv2s[i] = Vector2(smoothstep(0.0, JOIN * 0.5, out), flip)
	return [positions, colors, uvs, uv2s]


## How much higher (share) the front range must be so the raised edge reads as its lower slopes and not as a
## fence in front of it. Old worlds have a tall, spiky edge; there the front range rises behind the spikes.
static func _front_lift(env: GameEnvironment, heights: PackedFloat32Array, half: float) -> PackedFloat32Array:
	var edge := PackedFloat32Array()
	for c in COLUMNS:
		var a := TAU * float(c) / COLUMNS
		var dir := Vector2(sin(a), cos(a))
		var foot := dir * ((half - TUCK.x) / maxf(absf(dir.x), absf(dir.y)))
		edge.append(ground(env, heights, foot.x, foot.y))
	var out := PackedFloat32Array()
	for c in COLUMNS:
		var total := 0.0
		for k in range(-LIFT_SPAN, LIFT_SPAN + 1):
			total += edge[posmod(c + k, COLUMNS)]
		out.append(clampf(total / (LIFT_SPAN * 2 + 1) / LIFT_FROM - 1.0, 0.0, MAX_LIFT))
	return out


## Terrain height from the sampled grid (bilinear), which is what the edge chunks draw.
static func ground(env: GameEnvironment, heights: PackedFloat32Array, x: float, z: float) -> float:
	var n := TerrainBuilder.grid_size(env.config)
	if heights.size() < n * n:
		return env.get_height(x, z)
	var half := env.get_world_size() * 0.5
	var fx := clampf((x + half) / env.config.cell_size, 0.0, n - 1.001)
	var fz := clampf((z + half) / env.config.cell_size, 0.0, n - 1.001)
	var i := int(fx)
	var j := int(fz)
	var k := j * n + i
	return lerpf(lerpf(heights[k], heights[k + 1], fx - i), lerpf(heights[k + n], heights[k + n + 1], fx - i), fz - j)


static func _normals(p: PackedVector3Array) -> PackedVector3Array:
	var width := COLUMNS + 1
	var out := PackedVector3Array()
	out.resize(p.size())
	for r in ROWS:
		var above := mini(r + 1, ROWS - 1) * width
		var below := maxi(r - 1, 0) * width
		var row := r * width
		for c in width:
			var left := c - 1 if c > 0 else COLUMNS - 1
			var right := c + 1 if c < COLUMNS else 1
			out[row + c] = (p[above + c] - p[below + c]).cross(p[row + right] - p[row + left]).normalized()
	return out


func _add_sector(s: int, p: PackedVector3Array, n: PackedVector3Array, colors: PackedColorArray, uvs: PackedVector2Array,
		uv2s: PackedVector2Array, half: float) -> void:
	@warning_ignore("integer_division")
	var span := COLUMNS / SECTORS
	var width := COLUMNS + 1
	var first := s * span
	var side := span + 1
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	var v := PackedVector3Array()
	var vn := PackedVector3Array()
	var vc := PackedColorArray()
	var vu := PackedVector2Array()
	var vu2 := PackedVector2Array()
	for r in ROWS:
		var from := r * width + first
		v.append_array(p.slice(from, from + side))
		vn.append_array(n.slice(from, from + side))
		vc.append_array(colors.slice(from, from + side))
		vu.append_array(uvs.slice(from, from + side))
		vu2.append_array(uv2s.slice(from, from + side))
	var indices := PackedInt32Array()
	for r in ROWS - 1:
		for c in span:
			var a := r * side + c
			var b := a + 1
			var d := a + side
			var e := d + 1
			if _can_be_seen(v[a], v[b], v[d], half):
				indices.append(a)
				indices.append(b)
				indices.append(d)
			if _can_be_seen(v[b], v[e], v[d], half):
				indices.append(b)
				indices.append(e)
				indices.append(d)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = vn
	arrays[Mesh.ARRAY_COLOR] = vc
	arrays[Mesh.ARRAY_TEX_UV] = vu
	arrays[Mesh.ARRAY_TEX_UV2] = vu2
	arrays[Mesh.ARRAY_INDEX] = indices
	@warning_ignore("integer_division")
	triangles += indices.size() / 3
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.name = "Sector_%d" % s
	mi.mesh = mesh
	mi.material_override = material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(mi)


## False when the whole playable box lies behind the face.
static func _can_be_seen(a: Vector3, b: Vector3, c: Vector3, half: float) -> bool:
	var n := (c - a).cross(b - a)
	var best := (absf(n.x) + absf(n.z)) * half + n.y * (EYE_LEVELS.y if n.y > 0.0 else EYE_LEVELS.x)
	return best > n.dot(a)
