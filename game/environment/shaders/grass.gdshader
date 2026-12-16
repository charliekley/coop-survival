shader_type spatial;
render_mode cull_disabled;
// Ground cover (GrassField): one MultiMesh instance = one clump of thin tapered blades. Instances sit on a
// world-aligned lattice (chunk origin + lattice offset), so blades never swim as the camera moves; the
// vertex shader jitters each clump from a hash of its lattice point, plants every blade on the terrain's
// exact triangles (ground.gdshaderinc), picks the biome look from the grass mask, thins/shrinks blades by
// density, distance and chunk LOD, and bends them in the shared wind (wind.gdshaderinc) and away from the
// player. Blades grow out of the ground colour (darker at the root: fake AO) and lighten toward the tip.
// Mesh contract (GrassField.make_clump_mesh): VERTEX = (root x, t 0..1 along the blade, root z) with the
// root on a unit disc, UV = (side -1/0/1, blade random), UV2 = (blade yaw random, blade random 2).

#include "res://game/environment/shaders/ground.gdshaderinc"
#include "res://game/environment/shaders/wind.gdshaderinc"
#include "res://game/environment/shaders/heartbeat.gdshaderinc"

// Camera position (set every frame by GrassField; a uniform, not CAMERA_POSITION_WORLD, so the shadow pass
// shapes the blades identically). pixel_angle (ground.gdshaderinc) is set every frame too.
uniform vec3 view_origin = vec3(0.0);
uniform float radius = 30.0;
uniform float fade_fraction = 0.35;
uniform float far_widen = 1.6;
// Lattice spacing of this material's chunks (m) and the dense -> sparse transition.
uniform float spacing = 0.42;
uniform float lod_radius = 12.0;
uniform float lod_band = 6.0;
uniform float sparse_factor = 2.0;
uniform bool sparse = false;
uniform float clump_spread = 0.16;
uniform float root_sink = 0.03;
// Mask density x this = share of clumps alive (above 1: lush patches fill completely).
uniform float density_gain = 1.35;
// Surface normal Y range over which blades fade out on slopes (the terrain's exact triangles).
uniform vec2 slope_cut = vec2(0.8, 0.9);
// Per biome (meadow, grove, badlands, barrens).
uniform vec4 height_min = vec4(0.28, 0.3, 0.16, 0.18);
uniform vec4 height_max = vec4(0.62, 0.55, 0.34, 0.42);
uniform vec4 blade_width = vec4(0.03, 0.055, 0.03, 0.012);
uniform vec4 lean = vec4(0.35, 0.55, 0.5, 0.25);
uniform vec4 frill = vec4(0.0, 0.035, 0.0, 0.0);
uniform vec4 tip_glow = vec4(0.12, 0.35, 0.0, 0.15);
uniform vec3 tip_meadow : source_color = vec3(0.14, 0.56, 0.52);
uniform vec3 tip_grove : source_color = vec3(0.68, 0.42, 0.92);
uniform vec3 tip_badlands : source_color = vec3(0.82, 0.5, 0.26);
uniform vec3 tip_barrens : source_color = vec3(0.8, 0.82, 0.9);
uniform float root_darken = 0.45;
uniform float root_fade = 0.45;
uniform float tip_mix = 0.65;
// Tip offset (m per m of blade height) per unit of wind_bend().
uniform float blade_wind = 0.35;
uniform float push_radius = 0.75;
uniform float push_strength = 0.2;
// Blades near the camera are widened up to this factor within this radius (m): a lush carpet underfoot.
uniform float near_widen = 1.25;
uniform float near_widen_radius = 3.0;
// The density mask counts this much more near the camera (thin patches fill in underfoot).
uniform float near_fill = 1.6;
uniform vec2 near_fill_radius = vec2(4.0, 9.0);
uniform float blade_specular = 0.12;
uniform float glow = 0.0;
uniform float roughness = 0.8;
uniform float backlight = 0.2;

varying vec3 v_col;
varying vec3 v_glow;
varying vec3 v_up;
varying vec3 v_face;
varying float v_t;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	// Lattice key rounded to 1/16 m so float noise in the chunk offset never changes a clump's hash.
	vec2 key = floor(origin.xz * 16.0 + 0.5);
	float h1 = hash12(key);
	float h2 = hash12(key + vec2(17.31, 3.7));
	float h3 = hash12(key + vec2(-5.9, 41.2));
	float h4 = hash12(key + vec2(29.4, -13.1));
	float h5 = hash12(key + vec2(-37.7, -23.9));
	vec2 croot = origin.xz + (vec2(h1, h2) - 0.5) * spacing * 0.95;
	float dist = distance(croot, view_origin.xz);
	vec4 m = ground_mask_at(croot);
	// Dense chunks thin out to the sparse lattice's density (and widen to match) across the LOD band.
	float lod_t = sparse ? 1.0 : smoothstep(lod_radius - lod_band, lod_radius, dist);
	// Fade retiring clumps in staggered groups. Kept roots have identical jitter on both meshes.
	float keep = max(INSTANCE_CUSTOM.r, 1.0 - smoothstep(h4 * 0.65, h4 * 0.65 + 0.35, lod_t));
	float fill = mix(near_fill, 1.0, smoothstep(near_fill_radius.x, near_fill_radius.y, dist));
	float grow = clamp((m.r * density_gain * fill - h3) / 0.2, 0.0, 1.0);
	float fade = keep * (1.0 - smoothstep(radius * (1.0 - fade_fraction), radius, dist));
	if (grow <= 0.0 || fade <= 0.0) {
		VERTEX = vec3(0.0); // degenerate: nothing is rasterised
	} else {
		// Biome of this clump: picked by the mask weights, so borders mix both looks.
		float wm = max(1.0 - m.g - m.b - m.a, 0.0);
		float pick = h5 * (wm + m.g + m.b + m.a);
		int b = 0;
		vec3 tip = tip_meadow;
		if (pick > wm) { b = 1; tip = tip_grove; }
		if (pick > wm + m.g) { b = 2; tip = tip_badlands; }
		if (pick > wm + m.g + m.b) { b = 3; tip = tip_barrens; }
		float t = VERTEX.y;
		float cyaw = h1 * 6.2832;
		mat2 rot = mat2(vec2(cos(cyaw), sin(cyaw)), vec2(-sin(cyaw), cos(cyaw)));
		vec2 local = rot * VERTEX.xz;
		vec2 broot = croot + local * clump_spread;
		vec4 surf = ground_surface(broot);
		float hgt = mix(height_min[b], height_max[b], UV.y * 0.7 + h2 * 0.3) * mix(0.4, 1.0, grow) * fade;
		hgt *= smoothstep(slope_cut.x, slope_cut.y, surf.z);
		// Stable age and seed heads from existing clump and blade hashes.
		float age = smoothstep(.14,.92,h4*.68 + UV2.y*.32);
		float plume = smoothstep(.57,.88,UV2.y)*smoothstep(.38,.79,h4);
		float close_blade = 1.0-smoothstep(lod_radius*.48,lod_radius,dist);
		hgt *= mix(.76,1.19,age)+plume*.36;
		float yaw = UV2.x * 6.2832 + cyaw;
		vec2 face_dir = vec2(cos(yaw), sin(yaw));
		vec2 out_dir = length(local) > 0.01 ? normalize(local) : vec2(-face_dir.y, face_dir.x);
		float w = blade_width[b] * (0.7 + 0.6 * UV2.y) * mix(1.0, sparse_factor, lod_t);
		w *= mix(1.0, far_widen, smoothstep(0.0, radius, dist));
		w *= mix(near_widen, 1.0, smoothstep(0.0, near_widen_radius, distance(broot, view_origin.xz)));
		// Never thinner than about a pixel (thin far blades shimmer).
		w = max(w, pixel_angle * dist * 0.8);
		w *= (1.0 - t * t * 0.85 - t * 0.15) * mix(1.21,.88,age);
		w += blade_width[b] * plume * close_blade * smoothstep(.55,.84,t) * (1.-smoothstep(.84,1.,t)) * .86;
		vec2 bend = out_dir * lean[b] * hgt * t * t;
		float flex = mix(1.31,.66,age) * (1.0-.31*lod_t);
		bend += wind_bend(broot, UV.y * 6.2832) * blade_wind * hgt * t * t * flex;
		vec2 away = broot - view_origin.xz;
		float pd = length(away);
		float push = (1.0 - smoothstep(push_radius * 0.3, push_radius, pd)) * push_strength * t * t;
		bend += (pd > 0.001 ? away / pd : vec2(0.0)) * push * min(hgt / 0.3, 1.0);
		// Bent blades get lower, not longer.
		float bl = length(bend);
		float y = max(hgt * t - bl * bl / max(2.0 * hgt, 0.01), hgt * t * 0.25);
		vec2 fr = face_dir * frill[b] * sin(t * 13.0 + h2 * 6.2832) * t;
		vec2 xz = broot + bend + fr + face_dir * UV.x * w * 0.5;
		vec3 wp = vec3(xz.x, surf.x - root_sink + y, xz.y);
		VERTEX = wp - origin;
		vec3 up = surf.yzw;
		vec3 face_n = normalize(vec3(-face_dir.y, 0.15, face_dir.x));
		v_up = (VIEW_MATRIX * vec4(up, 0.0)).xyz;
		v_face = (VIEW_MATRIX * vec4(face_n, 0.0)).xyz;
		NORMAL = up;
		// Ground colour at the root, filtered like the terrain at this distance.
		vec3 ground = ground_albedo(vec3(broot.x, surf.x, broot.y), m, ground_lod(dist));
		float ao = mix(1.0 - root_darken, 1.0, smoothstep(0.0, root_fade, t));
		vec3 straw = b == 1 ? vec3(.94,.49,.76) : vec3(.88,.53,.115);
		vec3 tint = mix(tip * vec3(.57,.84,1.12), tip * vec3(1.44,1.13,.73),age);
		tint = mix(tint,straw,plume*smoothstep(.41,.78,t));
		tint = mix(tint,ground,.26*lod_t);
		vec3 tipc = mix(ground, tint * (0.85 + 0.3 * UV2.y), tip_mix);
		v_col = mix(ground, tipc, smoothstep(root_fade * 0.4, 1.0, t)) * ao;
		float pulse = heartbeat_pulse(wp);
		v_glow = tip * (tip_glow[b] * glow + pulse * 0.5) * t * t;
		v_t = t;
	}
}

void fragment() {
	ALBEDO = v_col;
	NORMAL = normalize(v_up * 0.8 + v_face * (FRONT_FACING ? 0.3 : -0.3));
	ROUGHNESS = roughness;
	SPECULAR = blade_specular;
	BACKLIGHT = v_col * backlight * v_t;
	EMISSION = v_glow;
}
