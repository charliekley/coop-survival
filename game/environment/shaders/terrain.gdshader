shader_type spatial;
// Stylized alien terrain, one material for the whole map (cheap: 10 noise taps + 1 wear tap).
// Vertex color G, B, A = soft biome blend weights of the glow grove, rust badlands and crystal barrens
// (the teal meadow is the remainder; R unused). See BiomeMap.blend_weights / TerrainBuilder. Per pixel the
// weights are redistributed by multi-scale noise where biomes mix, so borders interlock in patches
// instead of cross-fading along a line.
// Trails: `wear_map` (GroundWear levels, one texel per wear cell) blends the ground towards compacted,
// worn soil with soft, noisy edges, and flattens the moss bump and glow speckles there.
//
// Per biome: ground colours broken up by coarse/fine noise, a slope rock with sedimentary strata, and
// a bump-mapped surface (normal perturbed from the same noise via screen-space derivatives, so it costs
// no extra taps). Meadow: moss patches over violet upland soil; grove: dark violet moss with glowing
// specks; badlands: ochre/rust strata, dried mud cracks; barrens: pale crust with crystal glints that
// twinkle as the view moves. Faint bioluminescent speckles everywhere at night.

uniform vec3 moss_color : source_color = vec3(0.1, 0.44, 0.45);
uniform vec3 moss_dark : source_color = vec3(0.04, 0.24, 0.3);
uniform vec3 moss_light : source_color = vec3(0.3, 0.55, 0.42);
uniform vec3 soil_color : source_color = vec3(0.3, 0.22, 0.4);
uniform vec3 rock_color : source_color = vec3(0.34, 0.36, 0.42);
uniform vec3 rock_band : source_color = vec3(0.5, 0.48, 0.52);
uniform vec3 worn_soil : source_color = vec3(0.47, 0.39, 0.34);
uniform vec3 rim_color : source_color = vec3(0.45, 0.8, 1.0);
uniform vec3 night_glow_color : source_color = vec3(0.2, 1.0, 0.85);
uniform vec3 grove_moss : source_color = vec3(0.3, 0.12, 0.42);
uniform vec3 grove_dark : source_color = vec3(0.13, 0.05, 0.24);
uniform vec3 grove_rock : source_color = vec3(0.2, 0.15, 0.26);
uniform vec3 grove_glow : source_color = vec3(0.85, 0.3, 1.0);
uniform vec3 badlands_ground : source_color = vec3(0.68, 0.4, 0.16);
uniform vec3 badlands_dark : source_color = vec3(0.42, 0.2, 0.08);
uniform vec3 badlands_rock : source_color = vec3(0.78, 0.52, 0.3);
uniform vec3 badlands_band : source_color = vec3(0.55, 0.22, 0.12);
uniform vec3 badlands_pale : source_color = vec3(0.86, 0.72, 0.52);
uniform vec3 barrens_ground : source_color = vec3(0.5, 0.5, 0.6);
uniform vec3 barrens_dark : source_color = vec3(0.3, 0.29, 0.42);
uniform vec3 barrens_rock : source_color = vec3(0.46, 0.44, 0.56);
uniform vec3 barrens_glow : source_color = vec3(0.6, 0.5, 1.0);
uniform vec3 glint_color : source_color = vec3(0.7, 0.9, 1.0);
uniform float badlands_strata = 1.3;
// Banding frequency (per meter of height) of the slope rock in every biome.
uniform float rock_strata = 0.9;
// Phase change per pixel (radians) over which strata bands fade out (anti-aliasing).
uniform vec2 band_aa_range = vec2(0.6, 2.2);
uniform vec2 height_blend = vec2(2.0, 12.0);
uniform vec2 slope_blend = vec2(0.22, 0.48);
// Cliff faces (slope = 1 - normal.y): deeper, contrastier strata, vertical weathering streaks and
// ledges, so the stretched heightfield triangles of mesa walls and canyon sides read as layered rock.
uniform vec2 cliff_blend = vec2(0.45, 0.7);
uniform float cliff_strata_contrast = 0.55;
uniform float cliff_streak_strength = 0.35;
uniform float cliff_darken = 0.18;
// Layers, seams and streaks fade out over this distance (meters): far mountain walls would stripe.
uniform vec2 cliff_detail_fade = vec2(90.0, 220.0);
uniform sampler2D detail_noise : filter_linear_mipmap, repeat_enable;
uniform float detail_scale = 0.35;
uniform float macro_scale = 0.012;
uniform float detail_strength = 0.28;
// Bump strength of the fine and coarse noise (0 = flat shading).
uniform float bump_fine = 0.06;
uniform float bump_coarse = 0.35;
// Large-scale light/dark variation so distant slopes are not one flat colour.
uniform float macro_strength = 0.22;
uniform float rim_strength = 0.18;
uniform float rim_power = 3.0;
uniform float night_glow = 0.0;
uniform float glow_strength = 0.7;
// Ground sheen of the passing heartbeat wave (times its gain; keep it faint).
uniform float pulse_sheen = 0.2;
// Crystal glints in the barrens: cells per meter, share of cells that sparkle, brightness.
uniform float glint_density = 6.0;
uniform float glint_threshold = 0.985;
uniform float glint_strength = 2.5;
// Off on the Low preset: no bump mapping or glints (GameEnvironment.apply_graphics_preset).
uniform bool high_detail = true;
// Biome borders: noise scale (per meter) of the patches that interlock where biomes mix, how strongly
// they push the weights around, and how much the result is re-sharpened (1 = plain cross-fade).
uniform float blend_noise_scale = 0.03;
uniform float blend_noise_strength = 0.9;
uniform float blend_contrast = 1.6;
// Trail wear: R8 texture over the world, wear_rect = (corner x, corner z, 1 / extent in meters).
uniform sampler2D wear_map : filter_linear, repeat_disable, hint_default_black;
uniform vec3 wear_rect = vec3(-320.0, -320.0, 0.0015625);
// Wear (0..1) at which a trail starts to show and where it is fully worn.
uniform vec2 wear_visible = vec2(0.03, 0.6);
// Edge breakup: wear lookup jitter (meters) and how much noise scales the wear (soft, ragged edges).
uniform float wear_warp = 1.6;
uniform float wear_edge_noise = 0.7;
// How far fully worn ground goes towards worn_soil (keeps a hint of the biome's own colour).
uniform float worn_strength = 0.85;

#include "res://game/environment/shaders/heartbeat.gdshaderinc"

varying vec3 w_pos;
varying vec3 w_normal;
varying float v_pulse;

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_pulse = heartbeat_pulse(w_pos);
}

float triplanar(vec3 p, vec3 n, float s) {
	vec3 w = pow(abs(n), vec3(4.0));
	w /= (w.x + w.y + w.z);
	float x = texture(detail_noise, p.yz * s).r;
	float y = texture(detail_noise, p.xz * s).r;
	float z = texture(detail_noise, p.xy * s).r;
	return x * w.x + y * w.y + z * w.z;
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// 1 while a sine band of phase `ph` spans several pixels, fading to 0 as it nears the pixel size.
float band_aa(float ph) {
	return 1.0 - smoothstep(band_aa_range.x, band_aa_range.y, fwidth(ph));
}

// Bump mapping from a scalar height via screen-space derivatives (Mikkelsen's surface gradient).
vec3 bump(vec3 n, vec3 pos, float h) {
	vec3 dpdx = dFdx(pos);
	vec3 dpdy = dFdy(pos);
	float dhx = dFdx(h);
	float dhy = dFdy(h);
	vec3 r1 = cross(dpdy, n);
	vec3 r2 = cross(n, dpdx);
	float det = dot(dpdx, r1);
	vec3 grad = sign(det) * (dhx * r1 + dhy * r2);
	return normalize(abs(det) * n - grad);
}

void fragment() {
	vec3 n = normalize(w_normal);
	float fine = triplanar(w_pos, n, detail_scale);
	float coarse = triplanar(w_pos, n, detail_scale * 0.23);
	float macro = texture(detail_noise, w_pos.xz * macro_scale).r;
	float dist = length(VERTEX);

	float h = w_pos.y + (macro - 0.5) * 5.0;
	float height_t = smoothstep(height_blend.x, height_blend.y, h);
	float slope = 1.0 - n.y;
	float rock_t = smoothstep(slope_blend.x, slope_blend.y, slope + (coarse - 0.5) * 0.12);

	// Biome weights, redistributed per pixel by large + small noise (only matters where they mix).
	float bn1 = texture(detail_noise, w_pos.xz * blend_noise_scale).r * 0.65 + coarse * 0.35;
	float bn2 = texture(detail_noise, w_pos.xz * blend_noise_scale * 1.7 + vec2(0.43, 0.17)).r * 0.65 + fine * 0.35;
	vec4 bw = clamp(vec4(1.0 - COLOR.g - COLOR.b - COLOR.a, COLOR.g, COLOR.b, COLOR.a), 0.0, 1.0);
	bw *= max(vec4(1.0) + (vec4(bn1, bn2, 1.0 - bn1, 1.0 - bn2) - 0.5) * 2.0 * blend_noise_strength, vec4(0.0));
	bw = pow(bw + 1e-5, vec4(blend_contrast));
	bw /= max(bw.x + bw.y + bw.z + bw.w, 1e-4);
	float w_meadow = bw.x;
	float w_grove = bw.y;
	float w_bad = bw.z;
	float w_bar = bw.w;
	float patch = smoothstep(0.3, 0.9, coarse);
	float patch2 = smoothstep(0.35, 0.75, fine * 0.5 + macro * 0.5);
	// Sedimentary banding on slopes, wobbled by the noise so the bands are not ruler-straight.
	// Bands fade to their mean where they get thinner than a couple of pixels (no moire on far slopes,
	// which shows most without TAA, e.g. on the Low preset).
	float ph = w_pos.y * rock_strata * 6.2832;
	float ph_fine = w_pos.y * rock_strata * 23.0;
	float strata = 0.5 + 0.5 * sin(ph + coarse * 5.0 + macro * 3.0) * band_aa(ph);
	float strata_fine = 0.5 + 0.5 * sin(ph_fine + fine * 4.0) * band_aa(ph_fine);

	// Meadow: teal moss with darker and yellow-green patches; violet soil only on the uplands.
	vec3 meadow = mix(moss_color, moss_dark, patch * 0.8);
	meadow = mix(meadow, moss_light, smoothstep(0.55, 0.9, patch2) * 0.5);
	meadow = mix(meadow, soil_color * (0.85 + 0.3 * fine), height_t * (1.0 - patch * 0.5));
	vec3 meadow_rock = mix(rock_color, rock_band, strata * 0.6 + strata_fine * 0.2);
	meadow = mix(meadow, meadow_rock, rock_t);

	vec3 grove = mix(grove_moss, grove_dark, patch * 0.9);
	grove = mix(grove, grove_moss * 1.4, smoothstep(0.6, 0.95, patch2) * 0.4);
	grove = mix(grove, mix(grove_rock, grove_rock * 1.6, strata * 0.5), rock_t);

	// Badlands: banded sediment that shows most on slopes, dark cracks and pale dust in the flats.
	float bph = w_pos.y * badlands_strata;
	float bstrata = 0.5 + 0.5 * sin(bph + coarse * 6.0) * band_aa(bph);
	vec3 bad = mix(badlands_ground, badlands_dark, patch * 0.55 + bstrata * 0.2);
	bad = mix(bad, badlands_pale, smoothstep(0.55, 0.95, patch2) * 0.2);
	float crack = smoothstep(0.035, 0.0, abs(fine - 0.5)) * (1.0 - rock_t);
	bad = mix(bad, badlands_dark * 0.55, crack * 0.75);
	vec3 bad_rock = mix(badlands_rock, badlands_band, smoothstep(0.35, 0.65, strata));
	bad_rock = mix(bad_rock, badlands_pale, smoothstep(0.8, 0.95, strata_fine) * 0.5);
	bad = mix(bad, bad_rock * (0.85 + 0.3 * fine), rock_t);

	vec3 bar = mix(barrens_ground, barrens_dark, patch * 0.65 + (fine - 0.5) * 0.4);
	bar = mix(bar, barrens_rock * (0.8 + 0.4 * strata), rock_t);

	vec3 ground = meadow * w_meadow + grove * w_grove + bad * w_bad + bar * w_bar;
	// Cliff faces: strong layered bands (thick + thin), dark gaps between layers, vertical rain streaks
	// sampled from the noise stretched along the height (horizontal world coordinates only on walls).
	float cliff_t = smoothstep(cliff_blend.x, cliff_blend.y, slope + (coarse - 0.5) * 0.1);
	float layer = 0.5 + 0.5 * sin(ph * 0.5 + coarse * 4.0) * band_aa(ph * 0.5);
	float seam = smoothstep(0.9, 0.98, strata_fine) * band_aa(ph_fine);
	float streak = texture(detail_noise, vec2(w_pos.x + w_pos.z, w_pos.y * 0.08) * 0.35).r;
	float cliff_near = 1.0 - smoothstep(cliff_detail_fade.x, cliff_detail_fade.y, dist);
	vec3 cliff = ground * (1.0 - cliff_darken) * (1.0 + (layer - 0.5) * 2.0 * cliff_strata_contrast * cliff_near);
	cliff *= 1.0 - seam * 0.35 * cliff_near;
	cliff *= 1.0 + (streak - 0.5) * 2.0 * cliff_streak_strength * cliff_near;
	ground = mix(ground, cliff, cliff_t);
	// Trails worn in by players: compacted soil, ragged noisy edges, none on rock faces.
	vec2 wear_uv = (w_pos.xz + (vec2(coarse, fine) - 0.5) * 2.0 * wear_warp - wear_rect.xy) * wear_rect.z;
	float wear = texture(wear_map, wear_uv).r;
	float wear_n = fine * 0.55 + coarse * 0.45;
	float worn = smoothstep(wear_visible.x, wear_visible.y, wear * (1.0 + (wear_n - 0.5) * 2.0 * wear_edge_noise));
	worn *= 1.0 - rock_t;
	vec3 trodden = mix(ground, worn_soil * (0.8 + 0.4 * fine), 0.75);
	ground = mix(ground, trodden, worn * worn_strength);
	ground *= 1.0 + (fine - 0.5) * 2.0 * detail_strength;
	ground *= 1.0 + (macro - 0.5) * 2.0 * macro_strength;

	// Bump: coarse lumps everywhere, fine grain fading out with distance (no shimmer far away);
	// badlands cracks are grooves, worn trails are packed smooth.
	float fine_fade = 1.0 - smoothstep(25.0, 70.0, dist);
	if (high_detail) {
		float far_fade = 1.0 - smoothstep(60.0, 220.0, dist) * 0.8;
		float bump_h = coarse * bump_coarse * far_fade + fine * bump_fine * fine_fade - crack * w_bad * 0.04 * fine_fade;
		bump_h *= 1.0 - worn * 0.7;
		NORMAL = bump(NORMAL, VERTEX, bump_h);
	}

	ALBEDO = ground;
	ROUGHNESS = mix(0.95, 0.75, w_bar);
	SPECULAR = 0.2 + 0.2 * w_bar;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), rim_power);
	EMISSION = rim_color * fres * rim_strength * 0.3;

	// Barrens crystal glints: a few cells sparkle, and which ones changes with the view direction.
	if (high_detail && w_bar > 0.01) {
		vec2 cell = floor(w_pos.xz * glint_density);
		vec3 view_w = (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz;
		float sparkle = hash12(cell + floor(view_w.xz * 6.0) * 17.0);
		vec2 inner = fract(w_pos.xz * glint_density) - 0.5;
		float glint = step(glint_threshold, sparkle) * smoothstep(0.25, 0.0, length(inner)) * (1.0 - rock_t);
		EMISSION += glint_color * glint * w_bar * glint_strength * (1.0 - smoothstep(20.0, 45.0, dist)) * (0.35 + night_glow);
	}

	// Bioluminescent moss speckles (only on flat, low ground).
	float cluster = smoothstep(0.45, 0.7, coarse);
	float speck = smoothstep(0.74, 0.82, fine * 0.6 + texture(detail_noise, w_pos.xz * detail_scale * 2.7).r * 0.45) * cluster;
	float flat_mask = (1.0 - rock_t) * (1.0 - worn);
	float moss_mask = (1.0 - height_t) * flat_mask;
	vec3 glow_col = night_glow_color * moss_mask * w_meadow
		+ mix(night_glow_color, grove_glow, step(0.5, fine)) * flat_mask * w_grove * 1.8
		+ barrens_glow * flat_mask * w_bar * 0.6;
	// The heartbeat wave lights the speckles briefly (by day too) and sweeps a faint sheen over the ground.
	EMISSION += glow_col * speck * (night_glow + v_pulse) * glow_strength;
	vec3 sheen = night_glow_color * w_meadow + grove_glow * w_grove + barrens_glow * w_bar + badlands_pale * w_bad;
	EMISSION += sheen * flat_mask * v_pulse * pulse_sheen;
}
