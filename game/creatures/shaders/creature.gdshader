shader_type spatial;
render_mode cull_back;
// Opaque creature parts. See creature_common.gdshaderinc.

#include "res://game/creatures/shaders/creature_common.gdshaderinc"

void fragment() {
	vec3 c = creature_albedo(COLOR);
	ALBEDO = c;
	ROUGHNESS = roughness_value;
	RIM = rim;
	RIM_TINT = 0.5;
	EMISSION = creature_emission(COLOR, c);
}
