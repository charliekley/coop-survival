shader_type spatial;
// Rock formations (RockScatter): Blender vertex colour (neutral stone x baked AO, sRGB) times the
// per-instance biome tint (MultiMesh custom data), with world-height strata like the terrain's cliff
// rock (so rocks and cliffs read as one stone), triplanar grain and dust settling on top faces.

uniform sampler2D detail_noise : filter_linear_mipmap, repeat_enable;
uniform float grain_scale = 0.45;
uniform float grain_strength = 0.3;
// Strata bands per meter of height (match terrain.gdshader rock_strata) and their contrast.
uniform float strata_frequency = 0.9;
uniform float strata_strength = 0.22;
// Phase change per pixel (radians) over which bands fade out (anti-aliasing, as in the terrain).
uniform vec2 band_aa_range = vec2(0.6, 2.2);
uniform vec3 dust_color : source_color = vec3(0.78, 0.72, 0.62);
uniform float dust_amount = 0.35;
uniform float roughness = 0.9;

varying vec3 w_pos;
varying vec3 w_normal;
varying vec3 v_tint;

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_tint = INSTANCE_CUSTOM.rgb;
}

float triplanar(vec3 p, vec3 n, float s) {
	vec3 w = pow(abs(n), vec3(4.0));
	w /= (w.x + w.y + w.z);
	return texture(detail_noise, p.yz * s).r * w.x + texture(detail_noise, p.xz * s).r * w.y
		+ texture(detail_noise, p.xy * s).r * w.z;
}

void fragment() {
	vec3 n = normalize(w_normal);
	float grain = triplanar(w_pos, n, grain_scale);
	float coarse = triplanar(w_pos, n, grain_scale * 0.2);
	vec3 c = pow(COLOR.rgb, vec3(2.2)) * v_tint;
	float ph = w_pos.y * strata_frequency * 6.2832 + coarse * 5.0;
	float aa = 1.0 - smoothstep(band_aa_range.x, band_aa_range.y, fwidth(ph));
	float band = 0.5 + 0.5 * sin(ph) * aa;
	c *= 1.0 + (band - 0.5) * 2.0 * strata_strength;
	c *= 1.0 + (grain - 0.5) * 2.0 * grain_strength;
	float dust = smoothstep(0.55, 0.9, n.y) * smoothstep(0.35, 0.65, coarse) * dust_amount;
	c = mix(c, dust_color * v_tint, dust);
	ALBEDO = c;
	ROUGHNESS = roughness;
}
