shader_type spatial;
uniform bool coated = false;
uniform vec3 enamel : source_color = vec3(1.);
uniform vec3 stripe : source_color = vec3(1.);
uniform float finish_roughness = .65;

// The alpha channel identifies strips of running lights. UVs run in metres.
void fragment() {
	vec2 f = fract(UV);
	vec2 edge = min(f, 1.0 - f);
	float aa = clamp(max(fwidth(UV.x), fwidth(UV.y)), 0.002, 0.14);
	float seam = 1.0 - smoothstep(0.004, 0.008 + aa, min(edge.x, edge.y));
	float rivet = 1.0 - smoothstep(0.014, 0.018 + aa, length(edge - 0.055));
	float vent = step(0.35, f.x) * step(f.x, 0.65) * step(0.1, f.y) * step(f.y, 0.19)
		* step(0.48, fract(f.x * 32.0));
	float face = step(0.42, COLOR.r) * (1.0 - COLOR.a);
	float detail = (1.0 - smoothstep(0.015, 0.055, aa)) * face;
	float grit = fract(52.982 * fract(dot(floor(UV * 180.0), vec2(0.06711, 0.00584))));
	float stain = 0.95 + 0.05 * sin(dot(UV, vec2(4.1, 7.5)));
	vec3 base = COLOR.rgb;
	if (coated) {
		base = mix(base, enamel, face);
		base = mix(base, stripe, COLOR.a);
	}
	vec3 pigment = base * stain * (1.0 - detail * (0.48 * seam + 0.78 * rivet + 0.66 * vent + 0.09 * grit));
	ALBEDO = pigment;
	ROUGHNESS = coated ? mix(0.56, finish_roughness, face) : mix(0.56, 0.81, face);
	METALLIC = 0.24 * (1.0 - face);
	EMISSION = pigment * (0.045 + COLOR.a * 0.58);
}
