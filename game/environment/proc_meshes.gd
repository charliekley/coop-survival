class_name ProcMeshes
extends RefCounted
## Procedural stylized shapes for flora, rocks, wreckage and structures. All pure functions of
## their arguments (seeded noise only), so every peer builds identical collision.

const SEGMENTS_ROUND: int = 10
const BLADE_SEGMENTS: int = 3
## Default rock colours (underside -> top), e.g. the cave walls.
const ROCK_BOTTOM: Color = Color(0.4, 0.33, 0.48)
const ROCK_TOP: Color = Color(0.68, 0.55, 0.52)


## Surface of revolution around +Y. `profile` = (radius, y) per ring, bottom to top; ring_colors
## per ring (alpha = glow mask). `arc` limits the revolution (partial shells). `displace` +
## `displace_amount` push vertices radially (rocks); `rim_jag` roughens the open edges of shells.
static func lathe(profile: PackedVector2Array, ring_colors: PackedColorArray, segments: int = SEGMENTS_ROUND,
		arc: Vector2 = Vector2(0.0, TAU), smooth: bool = true, displace: FastNoiseLite = null,
		displace_amount: float = 0.0, rim_jag: float = 0.0, jag_seed: int = 0) -> ProcMesh:
	var full := absf((arc.y - arc.x) - TAU) < 0.001
	var cols := segments if full else segments + 1
	var y_min := profile[0].y
	var y_max := profile[0].y
	for p: Vector2 in profile:
		y_min = minf(y_min, p.y)
		y_max = maxf(y_max, p.y)
	var span := maxf(0.001, y_max - y_min)
	var jag := RandomNumberGenerator.new()
	jag.seed = jag_seed
	var grid: Array[PackedVector3Array] = []
	var uvx := PackedFloat32Array()
	for i in profile.size():
		var row := PackedVector3Array()
		var r := profile[i].x
		var y := profile[i].y
		for j in cols:
			var ang := arc.x + (arc.y - arc.x) * float(j) / float(segments)
			var rr := r
			var yy := y
			if rim_jag > 0.0:
				if i == profile.size() - 1:
					yy -= jag.randf() * rim_jag
				if not full and (j == 0 or j == cols - 1):
					rr -= jag.randf() * rim_jag * 0.5
			var p := Vector3(rr * cos(ang), yy, rr * sin(ang))
			if displace != null and displace_amount > 0.0:
				p *= 1.0 + displace.get_noise_3d(p.x, p.y, p.z) * displace_amount
			row.append(p)
		grid.append(row)
		uvx.append((profile[i].y - y_min) / span)
	return ProcMesh.from_grid(grid, ring_colors, uvx, full, smooth)


## Convenience: lathe with colors lerped between per-stop colors (stops at ring indices).
static func gradient_colors(count: int, bottom: Color, top: Color) -> PackedColorArray:
	var out := PackedColorArray()
	for i in count:
		out.append(bottom.lerp(top, float(i) / float(maxi(1, count - 1))))
	return out


## A bent tapering blade (double sided via material). Alpha ramps up to `tip_glow`.
static func blade(height: float, width: float, bend: float, c_base: Color, c_tip: Color, tip_glow: float) -> ProcMesh:
	var pm := ProcMesh.new()
	var prev_l := Vector3.ZERO
	var prev_r := Vector3.ZERO
	var prev_c := Color.BLACK
	var prev_t := 0.0
	for s in BLADE_SEGMENTS + 1:
		var t := float(s) / float(BLADE_SEGMENTS)
		var w := width * (1.0 - t * t) * 0.5
		var centre := Vector3(0.0, height * t, bend * t * t)
		var l := centre + Vector3(-w, 0.0, 0.0)
		var r := centre + Vector3(w, 0.0, 0.0)
		var col := c_base.lerp(c_tip, t)
		col.a = tip_glow * t * t
		if s > 0:
			pm.add_triangle(prev_l, prev_r, l, prev_c, prev_c, col, prev_t, prev_t, t)
			pm.add_triangle(prev_r, r, l, prev_c, col, col, prev_t, t, t)
		prev_l = l
		prev_r = r
		prev_c = col
		prev_t = t
	return pm


static func grass_tuft(seed_value: int, height: float) -> ProcMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var pm := ProcMesh.new()
	for i in 6:
		var h := height * rng.randf_range(0.6, 1.1)
		var b := blade(h, 0.22, rng.randf_range(0.15, 0.5) * h, Color(0.05, 0.32, 0.36), Color(0.35, 0.95, 0.75), 0.9)
		var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(rng.randf_range(-0.15, 0.15), 0.0, rng.randf_range(-0.15, 0.15)))
		pm.append(b, xf)
	return pm


## Flat scalloped fan standing on a short stem (coral-like), three copies at 60 degrees.
static func coral_fan(radius: float) -> ProcMesh:
	var pm := ProcMesh.new()
	var base_col := Color(0.35, 0.12, 0.5)
	var edge_col := Color(1.0, 0.35, 0.75, 1.0)
	var points := 9
	var half_angle := deg_to_rad(65.0)
	var one := ProcMesh.new()
	var stem := Vector3(0.0, 0.0, 0.0)
	var hub := Vector3(0.0, radius * 0.3, 0.0)
	for k in points - 1:
		var a0 := -half_angle + 2.0 * half_angle * float(k) / float(points - 1)
		var a1 := -half_angle + 2.0 * half_angle * float(k + 1) / float(points - 1)
		var r0 := radius * (0.85 + 0.15 * float(k % 2))
		var r1 := radius * (0.85 + 0.15 * float((k + 1) % 2))
		var p0 := hub + Vector3(sin(a0) * r0, cos(a0) * r0, 0.0)
		var p1 := hub + Vector3(sin(a1) * r1, cos(a1) * r1, 0.0)
		var glow := edge_col
		one.add_triangle(hub, p1, p0, base_col, glow, glow, 0.0, 1.0, 1.0)
	one.add_triangle(stem + Vector3(-0.05, 0, 0), hub, stem + Vector3(0.05, 0, 0), base_col, base_col, base_col)
	for i in 3:
		pm.append(one, Transform3D(Basis(Vector3.UP, TAU * float(i) / 3.0 * 0.5 + 0.4 * float(i)), Vector3.ZERO))
	return pm


static func bulb_tree(seed_value: int) -> ProcMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var trunk_h := rng.randf_range(4.5, 6.5)
	var prof := PackedVector2Array()
	var cols := PackedColorArray()
	var rings := 7
	for i in rings:
		var t := float(i) / float(rings - 1)
		prof.append(Vector2(lerpf(0.34, 0.13, t) + 0.05 * sin(t * 9.0), t * trunk_h))
		cols.append(Color(0.28, 0.16, 0.38).lerp(Color(0.55, 0.3, 0.55), t))
	var pm := lathe(prof, cols, 7)
	var bulb_r := rng.randf_range(0.9, 1.3)
	var bulb := lathe(_ellipsoid_profile(bulb_r, bulb_r * 1.15, 7), _bulb_colors(7, Color(0.15, 0.7, 0.7), Color(0.9, 0.35, 0.8, 1.0)), 9)
	pm.append(bulb, Transform3D(Basis(), Vector3(0.0, trunk_h + bulb_r * 0.8, 0.0)))
	for i in 3:
		var a := rng.randf() * TAU
		var r := bulb_r * rng.randf_range(0.28, 0.4)
		var small := lathe(_ellipsoid_profile(r, r * 1.2, 5), _bulb_colors(5, Color(0.6, 0.25, 0.7), Color(1.0, 0.7, 0.3, 1.0)), 7)
		var pos := Vector3(cos(a) * bulb_r * 0.95, trunk_h - rng.randf_range(0.2, 1.0), sin(a) * bulb_r * 0.95)
		pm.append(small, Transform3D(Basis(), pos))
	return pm


static func mushroom(seed_value: int) -> ProcMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var h := rng.randf_range(0.7, 1.4)
	var stem_prof := PackedVector2Array([Vector2(0.14, 0.0), Vector2(0.09, h * 0.5), Vector2(0.1, h)])
	var stem_cols := PackedColorArray([Color(0.75, 0.7, 0.6), Color(0.85, 0.8, 0.7), Color(0.9, 0.85, 0.75)])
	var pm := lathe(stem_prof, stem_cols, 6)
	var cap_r := rng.randf_range(0.45, 0.8)
	var cap_prof := PackedVector2Array()
	var cap_cols := PackedColorArray()
	var rings := 5
	for i in rings:
		var a := float(i) / float(rings - 1) * PI * 0.5
		cap_prof.append(Vector2(cos(a) * cap_r, h + sin(a) * cap_r * 0.55))
		var under := 1.0 - float(i) / float(rings - 1)
		var c := Color(0.95, 0.55, 0.15).lerp(Color(0.7, 0.2, 0.55), float(i) / float(rings - 1))
		c.a = under * 0.9
		cap_cols.append(c)
	pm.append(lathe(cap_prof, cap_cols, 9), Transform3D.IDENTITY)
	return pm


static func glow_stalk(seed_value: int) -> ProcMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var h := rng.randf_range(0.9, 1.8)
	var pm := blade(h, 0.07, rng.randf_range(0.2, 0.5), Color(0.1, 0.35, 0.4), Color(0.2, 0.9, 1.0), 0.3)
	var r := rng.randf_range(0.1, 0.16)
	var tip := lathe(_ellipsoid_profile(r, r * 1.3, 4), _bulb_colors(4, Color(0.2, 0.9, 1.0, 1.0), Color(0.6, 1.0, 1.0, 1.0)), 6)
	pm.append(tip, Transform3D(Basis(), Vector3(0.0, h * 0.97, h * 0.2 * 0.5)))
	return pm


## Lumpy boulder (flattened bottom). Use a few seeds as variants.
static func rock(seed_value: int, radius: float = 1.0, lumpiness: float = 0.35,
		bottom: Color = ROCK_BOTTOM, top: Color = ROCK_TOP) -> ProcMesh:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 0.9 / maxf(radius, 0.01)
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	var prof := PackedVector2Array()
	var cols := PackedColorArray()
	var rings := 7
	for i in rings:
		var a := -PI * 0.28 + float(i) / float(rings - 1) * (PI * 0.5 + PI * 0.28)
		prof.append(Vector2(cos(a) * radius, sin(a) * radius * 0.8))
		var t := float(i) / float(rings - 1)
		cols.append(bottom.lerp(top, t))
	var pm := lathe(prof, cols, 8, Vector2(0.0, TAU), false, noise, lumpiness)
	return pm


## Tilted standing stone slab with glowing rune band near the top.
static func standing_stone(height: float, width: float, seed_value: int) -> ProcMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var prof := PackedVector2Array([Vector2(width, 0.0), Vector2(width * 0.9, height * 0.5), Vector2(width * 0.75, height * 0.82), Vector2(width * 0.6, height * 0.88), Vector2(width * 0.35, height * 0.97), Vector2(0.0, height)])
	var base := Color(0.3, 0.26, 0.4)
	var rune := Color(0.4, 0.95, 0.9, 1.0)
	var cols := PackedColorArray([base, base, base.lerp(rune, 0.4), rune, base, base])
	cols[2].a = 0.0
	cols[3].a = 1.0
	cols[4].a = 0.0
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 0.5
	return lathe(prof, cols, 5, Vector2(0.0, TAU), false, noise, 0.12)


static func _ellipsoid_profile(rx: float, ry: float, rings: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in rings:
		var a := -PI * 0.5 + PI * float(i) / float(rings - 1)
		out.append(Vector2(maxf(0.0, cos(a)) * rx, sin(a) * ry))
	return out


static func _bulb_colors(count: int, bottom: Color, top: Color) -> PackedColorArray:
	var out := PackedColorArray()
	for i in count:
		var t := float(i) / float(maxi(1, count - 1))
		var c := bottom.lerp(top, t)
		c.a = clampf(0.25 + 0.75 * (1.0 - absf(t - 0.5) * 2.0), 0.0, 1.0) * maxf(bottom.a, top.a)
		out.append(c)
	return out


## Open box-ish plate (hull panel): flat slab with a jagged torn corner.
static func panel(size: Vector2, thickness: float, seed_value: int) -> ProcMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var hx := size.x * 0.5
	var hz := size.y * 0.5
	var metal := Color(0.55, 0.58, 0.62)
	var dark := Color(0.22, 0.2, 0.22)
	var pm := ProcMesh.new()
	var corners := [Vector3(-hx, 0, -hz), Vector3(hx, 0, -hz), Vector3(hx, 0, hz * rng.randf_range(0.2, 0.8)), Vector3(hx * rng.randf_range(0.0, 0.7), 0, hz), Vector3(-hx, 0, hz)]
	var top := Vector3(0.0, thickness, 0.0)
	for i in corners.size():
		var a: Vector3 = corners[i]
		var b: Vector3 = corners[(i + 1) % corners.size()]
		pm.add_triangle(Vector3.ZERO + top, b + top, a + top, metal, metal, dark)
		pm.add_triangle(a, a + top, b, dark, dark, dark)
		pm.add_triangle(b, a + top, b + top, dark, dark, dark)
	return pm
