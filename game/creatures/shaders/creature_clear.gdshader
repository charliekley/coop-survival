shader_type spatial;
render_mode cull_back, depth_draw_opaque;
// Translucent creature parts (parts named "*_Clear", e.g. the drifter's gas bladder): see-through in
// the middle, denser toward the silhouette like a jellyfish bell. See creature_common.gdshaderinc.

#include "res://game/creatures/shaders/creature_common.gdshaderinc"

uniform float opacity : hint_range(0.0, 1.0) = 0.3;
uniform float edge_power = 2.0;

void fragment() {
	vec3 c = creature_albedo(COLOR);
	float edge = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), edge_power);
	ALBEDO = c;
	ROUGHNESS = 0.25;
	SPECULAR = 0.6;
	EMISSION = creature_emission(COLOR, c) * (0.5 + edge);
	ALPHA = mix(opacity, 1.0, edge);
}
