shader_type spatial;
render_mode cull_disabled;
// The glow grove's luminous pool: dark violet water with slow interfering ripples and drifting motes
// of bioluminescence, brighter toward the centre and at night. Opaque (no refraction, cheap).

uniform vec3 deep_color : source_color = vec3(0.12, 0.05, 0.3);
uniform vec3 glow_color : source_color = vec3(0.4, 1.0, 0.9);
uniform float radius = 7.0;
uniform float ripple_scale = 1.3;
uniform float ripple_speed = 0.6;
uniform float glow_energy = 1.6;
uniform float night_glow : hint_range(0.0, 1.0) = 0.0;

#include "res://game/environment/shaders/heartbeat.gdshaderinc"

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec3 w = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 o = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec2 p = (w.xz - o.xz) * ripple_scale;
	float t = TIME * ripple_speed;
	float r1 = sin(length(p - vec2(1.3, -0.7)) * 3.1 - t * 2.0);
	float r2 = sin(length(p + vec2(2.1, 1.4)) * 2.3 - t * 1.6);
	float r3 = sin(dot(p, vec2(0.8, 0.6)) * 1.7 + t);
	float ripple = (r1 + r2 + r3) / 3.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(vec3(ripple * 0.08, 1.0, (r1 - r2) * 0.06), 0.0)).xyz);
	float centre = 1.0 - smoothstep(0.0, radius, length(w.xz - o.xz));
	// Drifting motes: a sparse grid of soft dots that slowly wander and pulse.
	vec2 g = p * 1.6 + vec2(t * 0.3, -t * 0.2);
	vec2 cell = floor(g);
	float h = hash12(cell);
	vec2 inner = fract(g) - 0.5 - (vec2(hash12(cell + 3.1), hash12(cell + 7.7)) - 0.5) * 0.6;
	float mote = step(0.82, h) * smoothstep(0.16, 0.0, length(inner)) * (0.6 + 0.4 * sin(TIME * 2.0 + h * 40.0));
	ALBEDO = deep_color;
	ROUGHNESS = 0.08;
	METALLIC = 0.0;
	SPECULAR = 0.6;
	float glow = (0.35 + 0.65 * night_glow + heartbeat_pulse(w)) * glow_energy;
	EMISSION = glow_color * (centre * centre * 0.5 + max(ripple, 0.0) * 0.15 * centre + mote * 1.5) * glow;
}
