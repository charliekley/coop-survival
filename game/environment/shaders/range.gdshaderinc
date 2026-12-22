// The rock of the mountains round the map, shared by the raised map edge (terrain.gdshader) and the range
// behind it (mountain_range.gdshader), so one runs into the other without a seam.
// Layers are read from the noise along the height: beds of uneven thickness, gently tilted and folded.

uniform vec3 range_meadow : source_color = vec3(0.17, 0.21, 0.28);
uniform vec3 range_meadow_bed : source_color = vec3(0.34, 0.31, 0.36);
uniform vec3 range_meadow_low : source_color = vec3(0.1, 0.24, 0.22);
uniform vec3 range_grove : source_color = vec3(0.14, 0.1, 0.22);
uniform vec3 range_grove_bed : source_color = vec3(0.29, 0.21, 0.35);
uniform vec3 range_grove_low : source_color = vec3(0.15, 0.08, 0.24);
uniform vec3 range_badlands : source_color = vec3(0.4, 0.18, 0.1);
uniform vec3 range_badlands_bed : source_color = vec3(0.68, 0.43, 0.27);
uniform vec3 range_badlands_low : source_color = vec3(0.47, 0.27, 0.13);
uniform vec3 range_barrens : source_color = vec3(0.21, 0.2, 0.33);
uniform vec3 range_barrens_bed : source_color = vec3(0.45, 0.45, 0.55);
uniform vec3 range_barrens_low : source_color = vec3(0.27, 0.26, 0.36);
// Beds per metre of height, and how far they are tilted and folded (metres of height).
uniform float range_bed_scale = 0.0085;
uniform float range_fold = 30.0;
// How dark gullies are and how bright ridges.
uniform vec2 range_relief = vec2(0.42, 1.28);

// Height along the beds at `p`. `fold` = broad noise 0..1.
float range_bed_height(vec3 p, float fold) {
	return p.y + p.x * 0.05 - p.z * 0.036 + (fold - 0.5) * range_fold;
}

// `bw` = meadow, grove, badlands, barrens. `beds`, `thin` (the same read finer), `grain` = noise 0..1. `ridge` 0 in a gully .. 1 on a crest.
// `loose` = scree and soil 0..1.
vec3 range_rock(vec4 bw, float beds, float thin, float grain, float ridge, float loose) {
	vec3 rock = range_meadow * bw.x + range_grove * bw.y + range_badlands * bw.z + range_barrens * bw.w;
	vec3 bed = range_meadow_bed * bw.x + range_grove_bed * bw.y + range_badlands_bed * bw.z + range_barrens_bed * bw.w;
	vec3 low = range_meadow_low * bw.x + range_grove_low * bw.y + range_badlands_low * bw.z + range_barrens_low * bw.w;
	float hard = smoothstep(0.38, 0.64, beds + (grain - 0.5) * 0.12);
	vec3 c = mix(rock, bed, hard * (0.55 + 0.35 * bw.z));
	// Thin dark partings between the beds.
	c *= mix(1.0, 0.72, smoothstep(0.55, 0.68, thin) * smoothstep(0.25, 0.55, grain));
	c *= 0.7 + 0.6 * grain;
	c = mix(c, low * (0.8 + 0.4 * grain), loose);
	return c * mix(range_relief.x, range_relief.y, ridge);
}
