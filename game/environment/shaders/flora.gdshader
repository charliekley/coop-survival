shader_type spatial;
render_mode cull_disabled;
// Flora / stones: vertex color = albedo, alpha = bioluminescence mask, UV.x = sway weight.
// The glow mask also flares as the heartbeat wave passes (heartbeat.gdshaderinc).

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

#include "res://game/environment/shaders/heartbeat.gdshaderinc"

varying float v_var;
varying float v_pulse;

void vertex() {
	vec4 origin = MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0);
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float k = UV.x * UV.x;
	float ph = TIME * sway_speed + origin.x * 0.35 + origin.z * 0.27;
	VERTEX.x += sin(ph + w.y * 0.6) * sway * k;
	VERTEX.z += cos(ph * 0.8 + w.y * 0.5) * sway * 0.7 * k;
	v_var = fract(sin(dot(origin.xz, vec2(12.9898, 78.233))) * 43758.5453);
	v_pulse = heartbeat_pulse(origin.xyz);
}

void fragment() {
	vec3 c = pow(mix(COLOR.rgb, COLOR.bgr, hue_variation * v_var), vec3(2.2)); // vertex colors are authored in sRGB
	ALBEDO = c;
	ROUGHNESS = roughness;
	RIM = 0.25;
	RIM_TINT = 0.5;
	float g = max(glow, glow_floor) + v_pulse;
	vec3 ec = clamp(mix(vec3(dot(c, vec3(0.3333))), c, emission_saturation), 0.0, 1.0);
	float facing = abs(dot(NORMAL, VIEW));
	EMISSION = ec * COLOR.a * g * glow_energy * mix(1.0, face_glow, facing);
}
