shader_type spatial;
// Stylized alien terrain: height/slope blend of three ground colors, triplanar noise detail,
// subtle fresnel rim and faint bioluminescent speckles on the moss at night.
// Vertex color R = footpath mask (lighter packed dirt).

uniform vec3 moss_color : source_color = vec3(0.1, 0.44, 0.45);
uniform vec3 moss_dark : source_color = vec3(0.05, 0.26, 0.32);
uniform vec3 soil_color : source_color = vec3(0.38, 0.22, 0.52);
uniform vec3 rock_color : source_color = vec3(0.74, 0.5, 0.22);
uniform vec3 path_color : source_color = vec3(0.62, 0.52, 0.4);
uniform vec3 rim_color : source_color = vec3(0.45, 0.8, 1.0);
uniform vec3 night_glow_color : source_color = vec3(0.2, 1.0, 0.85);
uniform vec2 height_blend = vec2(-1.0, 7.0);
uniform vec2 slope_blend = vec2(0.22, 0.48);
uniform sampler2D detail_noise : filter_linear_mipmap, repeat_enable;
uniform float detail_scale = 0.35;
uniform float macro_scale = 0.012;
uniform float detail_strength = 0.28;
uniform float rim_strength = 0.18;
uniform float rim_power = 3.0;
uniform float night_glow = 0.0;
uniform float glow_strength = 0.7;

varying vec3 w_pos;
varying vec3 w_normal;

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float triplanar(vec3 p, vec3 n, float s) {
	vec3 w = pow(abs(n), vec3(4.0));
	w /= (w.x + w.y + w.z);
	float x = texture(detail_noise, p.yz * s).r;
	float y = texture(detail_noise, p.xz * s).r;
	float z = texture(detail_noise, p.xy * s).r;
	return x * w.x + y * w.y + z * w.z;
}

void fragment() {
	vec3 n = normalize(w_normal);
	float fine = triplanar(w_pos, n, detail_scale);
	float coarse = triplanar(w_pos, n, detail_scale * 0.23);
	float macro = texture(detail_noise, w_pos.xz * macro_scale).r;

	float h = w_pos.y + (macro - 0.5) * 5.0;
	float height_t = smoothstep(height_blend.x, height_blend.y, h);
	float slope = 1.0 - n.y;
	float rock_t = smoothstep(slope_blend.x, slope_blend.y, slope + (coarse - 0.5) * 0.12);

	vec3 low = mix(moss_color, moss_dark, smoothstep(0.3, 0.9, coarse) * 0.8);
	vec3 ground = mix(low, soil_color, height_t);
	ground = mix(ground, rock_color, rock_t);
	ground = mix(ground, path_color * (0.85 + 0.3 * fine), clamp(COLOR.r, 0.0, 1.0));
	ground *= 1.0 + (fine - 0.5) * 2.0 * detail_strength;

	ALBEDO = ground;
	ROUGHNESS = 0.92;
	SPECULAR = 0.2;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), rim_power);
	EMISSION = rim_color * fres * rim_strength * 0.3;

	// Bioluminescent moss speckles (only on flat, low ground).
	float cluster = smoothstep(0.45, 0.7, coarse);
	float speck = smoothstep(0.74, 0.82, fine * 0.6 + texture(detail_noise, w_pos.xz * detail_scale * 2.7).r * 0.45) * cluster;
	float moss_mask = (1.0 - height_t) * (1.0 - rock_t) * (1.0 - COLOR.r);
	EMISSION += night_glow_color * speck * moss_mask * night_glow * glow_strength;
}
