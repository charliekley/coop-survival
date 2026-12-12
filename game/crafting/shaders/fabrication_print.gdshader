shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, shadows_disabled, unshaded;
// Hologram print: built below a rising cut plane (cyan fresnel body with scanlines), a bright glowing
// line at the cut, and only a faint fresnel wireframe above it. Heights are in the print bed's space.

uniform float progress : hint_range(0.0, 1.0) = 0.0;
// Bed space -> world is `bed_xform`; we need the inverse to get the height of a fragment above the bed.
uniform mat4 bed_inv;
uniform float base_y = 0.0;
uniform float height = 0.3;
uniform vec3 holo_color : source_color = vec3(0.25, 0.85, 1.0);
uniform vec3 cut_color : source_color = vec3(0.85, 1.0, 1.0);
uniform float cut_width = 0.025;
uniform float scan_density = 120.0;
uniform float body_alpha = 0.9;
uniform float ghost_alpha = 0.4;
uniform sampler2D card_tex : source_color, filter_linear;
uniform float use_card = 0.0;

void fragment() {
	vec3 world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float y = (bed_inv * vec4(world, 1.0)).y;
	float t = clamp((y - base_y) / max(height, 0.001), 0.0, 1.0);
	float fres = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.2);
	float scan = 0.5 + 0.5 * sin(y * scan_density - TIME * 6.0);
	vec3 base = holo_color;
	float alpha_card = 1.0;
	if (use_card > 0.5) {
		vec4 c = texture(card_tex, UV);
		base = mix(holo_color, c.rgb, 0.55);
		alpha_card = c.a;
	}
	vec3 col;
	float a;
	if (t <= progress) {
		col = base * (0.55 + 0.45 * scan) + holo_color * fres * 0.9;
		a = body_alpha;
		float line = 1.0 - smoothstep(0.0, cut_width / max(height, 0.001) * 3.0, progress - t);
		col = mix(col, cut_color * 2.0, line);
		a = mix(a, 1.0, line);
	} else {
		col = holo_color * (0.35 + 0.65 * fres) * (0.6 + 0.4 * scan);
		a = ghost_alpha * (0.25 + 0.75 * fres) * (0.5 + 0.5 * scan);
	}
	ALBEDO = col;
	ALPHA = a * alpha_card;
}
