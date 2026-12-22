shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
// A school of small lights turning slowly in the glowing pool (WorldChanges). One MultiMesh of flat quads:
// INSTANCE_CUSTOM = (distance from the middle, phase, size, brightness). Seen only after dark.

uniform vec3 tint : source_color = vec3(1.0, 0.86, 0.58);
uniform float night = 0.0;
varying flat float bright;

void vertex() {
	float r = INSTANCE_CUSTOM.x;
	float t = TIME * (0.10 + 0.05 * INSTANCE_CUSTOM.w);
	float a = INSTANCE_CUSTOM.y * 6.2832 + t + 0.25 * sin(t * 2.3 + INSTANCE_CUSTOM.y * 9.0);
	r += 0.55 * sin(t * 1.7 + INSTANCE_CUSTOM.y * 21.0);
	VERTEX = VERTEX * INSTANCE_CUSTOM.z + vec3(cos(a) * r, 0.0, sin(a) * r);
	bright = INSTANCE_CUSTOM.w * (0.75 + 0.25 * sin(TIME * 1.1 + INSTANCE_CUSTOM.y * 40.0));
}

void fragment() {
	float d = length(UV - 0.5) * 2.0;
	float body = smoothstep(1.0, 0.0, d);
	ALBEDO = tint * (body * body * 0.7 + smoothstep(0.3, 0.0, d) * 1.6) * bright * night;
}
