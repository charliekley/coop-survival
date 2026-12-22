shader_type spatial;
render_mode cull_disabled;
// Flora / stones: vertex color = albedo, alpha = bioluminescence mask, UV.x = sway weight,
// UV.y = line phase: a thin groove darkens every half-integer of it (gills, ribs, leaf veins, growth
// rings; tools/blender/organic.py), so fine detail needs no triangles. Off while line_depth is 0.
// The glow mask also flares as the heartbeat wave passes (heartbeat.gdshaderinc).
// Plants sway in the shared wind (wind.gdshaderinc, same gusts as the grass) and their lowest
// base_height metres blend into the ground colour under them and darken (ground.gdshaderinc), so they
// grow out of the terrain instead of standing on it. Landmarks and stones leave sway / base_blend at 0.

uniform float glow : hint_range(0.0, 1.0) = 0.0;
uniform float glow_floor : hint_range(0.0, 1.0) = 0.0;
uniform float glow_energy = 1.0;
// Glow reads as light inside the tissue, not paint: a richer version of the surface colour, dimmer on
// faces pointing at the camera (face_glow) and fullest at the silhouette.
uniform float face_glow : hint_range(0.0, 1.0) = 0.3;
uniform float emission_saturation = 1.1;
uniform float sway = 0.1;
uniform float sway_speed = 1.4;
uniform float hue_variation = 0.55;
uniform float roughness = 0.65;
// Tilts shading normals towards the sky, on both sides of a leaf: thin tissue scatters light, so shaded
// sides stay readable instead of going black.
uniform float soft_light : hint_range(0.0, 1.0) = 0.0;
uniform float line_depth : hint_range(0.0, 1.0) = 0.0;
// Soft blotches in the tissue (one noise sample in model space); off at 0 or beyond mottle_range.
uniform float mottle : hint_range(0.0, 1.0) = 0.0;
uniform float mottle_scale = 0.11;

uniform float base_blend : hint_range(0.0, 1.0) = 0.0;
uniform float base_darken : hint_range(0.0, 1.0) = 0.0;
uniform float base_height = 0.35;

#include "res://game/environment/shaders/heartbeat.gdshaderinc"
#include "res://game/environment/shaders/ground.gdshaderinc"
#include "res://game/environment/shaders/wind.gdshaderinc"

varying float v_var;
varying float v_pulse;
varying float v_base;
varying vec3 v_ground;
varying vec3 v_model;

void vertex() {
	vec4 origin = MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0);
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float k = UV.x * UV.x;
	v_model = VERTEX;
	v_var = fract(sin(dot(origin.xz, vec2(12.9898, 78.233))) * 43758.5453);
	if (sway > 0.0) {
		// Wind bend (world space) plus a little leaf flutter, moved into model space.
		float close_leaf = 1.0-smoothstep(13.,39.,distance(CAMERA_POSITION_WORLD,origin.xyz));
		float ph = TIME * sway_speed * mix(.73,1.23,v_var) + origin.x * 0.35 + origin.z * 0.27;
		vec2 bend = wind_bend(origin.xz, v_var * 6.2832) * 0.8;
		bend += vec2(sin(ph + w.y * 0.6), cos(ph * 0.8 + w.y * 0.5) * 0.7) * (0.25*close_leaf*wind_strength);
		VERTEX += inverse(mat3(MODEL_MATRIX)) * vec3(bend.x, 0.0, bend.y) * sway * k * mix(.72,1.21,v_var);
	}
	v_pulse = heartbeat_pulse(origin.xyz);
	v_base = 0.0;
	v_ground = vec3(0.0);
	if (base_blend > 0.0 || base_darken > 0.0) {
		float scale = length(MODEL_MATRIX[1].xyz);
		v_base = 1.0 - smoothstep(0.0, base_height * scale, w.y - origin.y);
		v_ground = ground_albedo(w, ground_mask_at(w.xz), ground_lod(length(w - CAMERA_POSITION_WORLD)));
	}
}

void fragment() {
	vec3 c = pow(mix(COLOR.rgb, COLOR.bgr, hue_variation * v_var), vec3(2.2)); // vertex colors are authored in sRGB
	if (mottle > 0.0) {
		vec2 q = v_model.xz + v_model.y * vec2(0.43, -0.71) + v_var;
		c *= 1.0 + mottle * (texture(detail_noise, q * mottle_scale).r - 0.5) * 2.0;
	}
	float lit = 1.0;
	if (line_depth > 0.0) {
		float w = fwidth(UV.y);
		float groove = 1.0 - smoothstep(0.0, 0.2 + w, abs(fract(UV.y) - 0.5));
		lit = 1.0 - line_depth * groove * clamp(1.6 - 2.0 * w, 0.0, 1.0);
		c *= lit;
	}
	float b = v_base * v_base * (3.0 - 2.0 * v_base);
	ALBEDO = mix(c, v_ground, b * base_blend) * (1.0 - b * base_darken);
	NORMAL = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz, soft_light));
	ROUGHNESS = roughness;
	RIM = 0.25;
	RIM_TINT = 0.5;
	float g = max(glow, glow_floor) + v_pulse;
	vec3 ec = clamp(mix(vec3(dot(c, vec3(0.3333))), c, emission_saturation), 0.0, 1.0);
	float facing = abs(dot(NORMAL, VIEW));
	// Cooler edges and a warm core along the existing luminous veins.
	float edge = 1.0-facing;
	vec3 tissue = mix(ec, ec.bgr, glow * edge * edge * 0.32);
	EMISSION = tissue * COLOR.a * lit * g * glow_energy * (mix(1.0, face_glow, facing) + glow * 0.34);
	EMISSION += c * glow * edge * edge * .12;
}
