// Creature models (tools/blender/creatures_models.py): vertex colour = albedo (sRGB) x baked AO,
// vertex alpha = glow mask. One material per creature, so the glow and the hit flash stay local.

uniform float glow : hint_range(0.0, 1.0) = 0.0;
uniform float glow_floor : hint_range(0.0, 1.0) = 0.15;
uniform float glow_energy = 2.5;
uniform vec3 flash_color : source_color = vec3(1.0, 0.25, 0.2);
uniform float flash = 0.0;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.7;
uniform float rim = 0.25;

vec3 creature_albedo(vec4 col) {
	return pow(col.rgb, vec3(2.2)); // vertex colours are authored in sRGB
}

vec3 creature_emission(vec4 col, vec3 albedo) {
	return albedo * col.a * mix(glow_floor, 1.0, glow) * glow_energy + flash_color * flash;
}
