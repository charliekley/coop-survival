// The terrain's ground, for things that grow out of it (grass, flora bases). GrassField / EnvMaterials
// feed the terrain height grid, the grass mask (R density, G/B/A grove/badlands/barrens weights) and the
// terrain shader's own colour uniforms (copied from terrain.gdshader's defaults), so blades and plant
// bases take the ground colour right where they stand. ground_albedo() is terrain.gdshader's flat-ground
// colour (no slope rock or cliffs: nothing grows there); keep the two in step.

uniform sampler2D ground_height_map : filter_nearest, repeat_disable;
uniform sampler2D ground_mask : filter_linear, repeat_disable;
// Height grid: vertices per side, metres per cell, half the world size. Mask: texels per side, metres per texel.
uniform int ground_n = 321;
uniform float ground_cell = 2.0;
uniform float ground_half = 320.0;
uniform int mask_n = 321;
uniform float mask_cell = 2.0;
uniform sampler2D detail_noise : filter_linear_mipmap, repeat_enable;
// View angle of one screen pixel (radians): picks the noise mip the terrain uses at a distance.
uniform float pixel_angle = 0.0016;
uniform float detail_scale = 0.35;
uniform float macro_scale = 0.012;
uniform float detail_strength = 0.28;
uniform float macro_strength = 0.22;
uniform vec2 height_blend = vec2(2.0, 12.0);
uniform vec3 moss_color : source_color = vec3(0.1, 0.44, 0.45);
uniform vec3 moss_dark : source_color = vec3(0.04, 0.24, 0.3);
uniform vec3 moss_light : source_color = vec3(0.3, 0.55, 0.42);
uniform vec3 soil_color : source_color = vec3(0.3, 0.22, 0.4);
uniform vec3 grove_moss : source_color = vec3(0.3, 0.12, 0.42);
uniform vec3 grove_dark : source_color = vec3(0.13, 0.05, 0.24);
uniform vec3 badlands_ground : source_color = vec3(0.68, 0.4, 0.16);
uniform vec3 badlands_dark : source_color = vec3(0.42, 0.2, 0.08);
uniform vec3 badlands_pale : source_color = vec3(0.86, 0.72, 0.52);
uniform vec3 barrens_ground : source_color = vec3(0.5, 0.5, 0.6);
uniform vec3 barrens_dark : source_color = vec3(0.3, 0.29, 0.42);

// Terrain height and surface normal at world x/z: the terrain mesh's own triangles (each grid quad is
// split along its (i+1, j)-(i, j+1) diagonal, see TerrainBuilder.chunk_arrays).
vec4 ground_surface(vec2 xz) {
	vec2 g = clamp((xz + ground_half) / ground_cell, vec2(0.0), vec2(float(ground_n) - 1.001));
	ivec2 c = ivec2(floor(g));
	vec2 f = g - vec2(c);
	float h00 = texelFetch(ground_height_map, c, 0).r;
	float h10 = texelFetch(ground_height_map, c + ivec2(1, 0), 0).r;
	float h01 = texelFetch(ground_height_map, c + ivec2(0, 1), 0).r;
	float h11 = texelFetch(ground_height_map, c + ivec2(1, 1), 0).r;
	float h;
	vec2 slope;
	if (f.x + f.y <= 1.0) {
		h = h00 + f.x * (h10 - h00) + f.y * (h01 - h00);
		slope = vec2(h10 - h00, h01 - h00);
	} else {
		h = h11 + (1.0 - f.x) * (h01 - h11) + (1.0 - f.y) * (h10 - h11);
		slope = vec2(h11 - h01, h11 - h10);
	}
	return vec4(h, normalize(vec3(-slope.x, ground_cell, -slope.y)));
}

// R = grass density 0..1, G/B/A = grove/badlands/barrens weights.
vec4 ground_mask_at(vec2 xz) {
	vec2 uv = ((xz + ground_half) / mask_cell + 0.5) / float(mask_n);
	return textureLod(ground_mask, uv, 0.0);
}

// Mip of the detail noise the terrain samples at `dist` metres from the camera.
float ground_lod(float dist) {
	return log2(max(dist * pixel_angle * detail_scale * float(textureSize(detail_noise, 0).x), 1.0));
}

// `lod` = mip of the detail noise (ground_lod: match the terrain's filtering at that distance).
vec3 ground_albedo(vec3 p, vec4 m, float lod) {
	float macro = textureLod(detail_noise, p.xz * macro_scale, 0.0).r;
	p.xz += (macro - 0.5) * vec2(1.52, -0.97);
	float fine = textureLod(detail_noise, p.xz * detail_scale, lod).r;
	float coarse = textureLod(detail_noise, p.xz * detail_scale * 0.23, max(lod - 2.0, 0.0)).r;
	float h = p.y + (macro - 0.5) * 5.0;
	float height_t = smoothstep(height_blend.x, height_blend.y, h);
	float patch = smoothstep(0.3, 0.9, coarse);
	float patch2 = smoothstep(0.35, 0.75, fine * 0.5 + macro * 0.5);
	float w_grove = m.g;
	float w_bad = m.b;
	float w_bar = m.a;
	float w_meadow = clamp(1.0 - w_grove - w_bad - w_bar, 0.0, 1.0);
	vec3 meadow = mix(moss_color, moss_dark, patch * 0.8);
	meadow = mix(meadow, moss_light, smoothstep(0.55, 0.9, patch2) * 0.5);
	meadow = mix(meadow, soil_color * (0.85 + 0.3 * fine), height_t * (1.0 - patch * 0.5));
	vec3 grove = mix(grove_moss, grove_dark, patch * 0.9);
	grove = mix(grove, grove_moss * 1.4, smoothstep(0.6, 0.95, patch2) * 0.4);
	vec3 bad = mix(badlands_ground, badlands_dark, patch * 0.55 + 0.1);
	bad = mix(bad, badlands_pale, smoothstep(0.55, 0.95, patch2) * 0.2);
	vec3 bar = mix(barrens_ground, barrens_dark, patch * 0.65 + (fine - 0.5) * 0.4);
	vec3 ground = meadow * w_meadow + grove * w_grove + bad * w_bad + bar * w_bar;
	ground *= 1.0 + (fine - 0.5) * 2.0 * detail_strength;
	ground *= 1.0 + (macro - 0.5) * 2.0 * macro_strength;
	return ground;
}
