shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;
// Soft burnt-ground patch drawn on a flat quad (UV 0..1).

uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform float strength = 0.88;

void fragment() {
	vec2 uv = UV - 0.5;
	float d = length(uv) * 2.0;
	float n = texture(noise, UV * 2.5).r;
	float a = smoothstep(1.0, 0.25, d + (n - 0.5) * 0.7);
	ALBEDO = vec3(0.025, 0.02, 0.03);
	ROUGHNESS = 1.0;
	ALPHA = a * strength;
}
