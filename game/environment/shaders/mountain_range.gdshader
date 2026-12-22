shader_type spatial;
// The mountain range outside the map (MountainRange): lit and fogged like the terrain it continues, but far
// cheaper. COLOR = biome weights. UV = place in the baked ring, UV2 = (share of the baked relief, ring mirrored).
// range_detail holds the four biome characters stacked: RG fine slope (outward, sideways), B ridge / gully,
// A loose ground. Most of the ring is one biome, so usually one of the four is read.
render_mode specular_disabled, shadows_disabled;

#include "res://game/environment/shaders/range.gdshaderinc"

uniform sampler2D detail_noise : filter_linear_mipmap, repeat_enable;
uniform sampler2D range_detail : filter_linear_mipmap, repeat_enable;
uniform float detail_strips = 4.0;
uniform float detail_rows = 256.0;
// Slope a full channel stands for, and how strongly it is drawn.
uniform float fine_slope = 2.0;
uniform float fine_gain = 1.15;

varying vec3 w_pos;

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec4 strip(vec2 uv, float index, vec2 dx, vec2 dy) {
	float v = clamp(uv.y, 1.5 / detail_rows, 1.0 - 1.5 / detail_rows);
	return textureGrad(range_detail, vec2(uv.x, (v + index) / detail_strips), dx, dy);
}

void fragment() {
	vec2 scale = vec2(1.0, 1.0 / detail_strips);
	vec2 dx = dFdx(UV) * scale;
	vec2 dy = dFdy(UV) * scale;
	vec4 baked = vec4(0.0);
	if (COLOR.r > 0.01) baked += COLOR.r * strip(UV, 0.0, dx, dy);
	if (COLOR.g > 0.01) baked += COLOR.g * strip(UV, 1.0, dx, dy);
	if (COLOR.b > 0.01) baked += COLOR.b * strip(UV, 2.0, dx, dy);
	if (COLOR.a > 0.01) baked += COLOR.a * strip(UV, 3.0, dx, dy);
	baked = mix(vec4(0.5, 0.5, 0.55, 0.0), baked, UV2.x);
	vec2 slope = (baked.rg - 0.5) * 2.0 * fine_slope * fine_gain;
	vec2 out_dir = normalize(w_pos.xz);
	vec2 side_dir = vec2(out_dir.y, -out_dir.x) * UV2.y;
	vec2 tilt = out_dir * slope.x + side_dir * slope.y;
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	n = normalize(n / max(n.y, 0.12) - vec3(tilt.x, 0.0, tilt.y));

	float fold = texture(detail_noise, w_pos.xz * 0.0004).r;
	float level = range_bed_height(w_pos, fold) * range_bed_scale;
	float beds = texture(detail_noise, vec2(level, fold * 0.35 + 0.2)).r;
	float thin = texture(detail_noise, vec2(level * 4.3, fold * 0.35 + 0.7)).r;
	float grain = texture(detail_noise, vec2(w_pos.x + w_pos.z, w_pos.y * 0.8 + w_pos.x * 0.3) * 0.021).r;
	float loose = clamp(baked.a + smoothstep(0.72, 0.9, n.y + (grain - 0.5) * 0.2), 0.0, 1.0);
	ALBEDO = range_rock(COLOR, beds, thin, grain, baked.b, loose);
	AO = mix(0.55, 1.0, baked.b);
	ROUGHNESS = 1.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
