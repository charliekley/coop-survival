shader_type spatial;
render_mode cull_back;
// Hard-surface props from tools/blender (escape pod, wreckage), no textures:
//   COLOR.rgb = sRGB albedo x baked AO, COLOR.a = glow mask (lights, screens)
//   UV.x = roughness, UV.y = metallic, UV2.x = weathering (0 indoors .. 1 outer hull)
// On top, world-space noise adds what vertex colours are too coarse for: mottled grime, soot blooms
// and scorch that climbs from the ground, fine scratches in the roughness, and panel-to-panel variation.

uniform sampler2D detail_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
// Noise tiles per metre at the coarse and fine scale.
uniform float coarse_scale = 0.23;
uniform float fine_scale = 1.9;
uniform float grime_strength = 0.22;
uniform float scorch_strength = 0.6;
// Scorch fades out between these heights above the ground (m), measured in world space.
uniform vec2 scorch_height = vec2(0.0, 1.2);
// Per instance: how high the model origin sits above the ground (props lying on their side, wreck
// sections whose origin is on their axis).
instance uniform float ground_offset = 0.0;
uniform vec3 scorch_color : source_color = vec3(0.035, 0.03, 0.03);
uniform vec3 grime_color : source_color = vec3(0.23, 0.22, 0.2);
uniform float scratch_strength = 0.25;
uniform float glow_energy = 3.0;
// 0..1 multiplier on the glow (e.g. a prop whose lights are off).
uniform float glow = 1.0;
// How much darker the lit parts' own paint is: a display mark or a lamp glass that also reflects its full pale
// colour goes white in direct sun, and still reads as lit with the power off.
uniform float glow_paint_dim = 0.72;
// 0..1 how black the glowing parts turn (dead seams: without it their pale paint still reads as lit by day).
uniform float dead = 0.0;
// Pale paint on the outside (the pod's ivory) keeps reading as off-white in shade: under the violet sky
// light it went grey. A faint warm self-light on bright, non-metal, weathered (exterior) surfaces, in
// proportion to the albedo, so lit faces barely change and nothing looks unlit.
uniform vec3 paint_shade_tint : source_color = vec3(1.0, 0.93, 0.82);
uniform float paint_shade_lift = 0.85;
// 0 by day .. 1 at night (PropModel.set_night): the lift is a daylight correction, so it fades out with the
// light. Without this the pale hulls lit themselves in patches after dark.
uniform float night = 0.0;
// Share of the lift left at full night: just enough that a hull facing away from the moon keeps its shape.
uniform float night_lift = 0.1;
// Pale paint is rough satin, not glossy: less specular and a roughness floor, so it does not mirror the
// violet sky like polished metal; streaks and micro mottling are mostly left off it (paint_clean).
uniform float paint_specular = 0.2;
uniform float paint_roughness = 0.7;
uniform float paint_clean = 0.7;
// Albedo luminance (linear) over which a surface counts as pale paint, and the weathering band that
// marks the outside of a hull.
uniform vec2 paint_luma = vec2(0.22, 0.42);
uniform vec2 paint_weather = vec2(0.12, 0.25);

varying vec3 v_world;
varying vec3 v_wnormal;
varying float v_height;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wnormal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_height = v_world.y - MODEL_MATRIX[3].y + ground_offset;
}

float tri_noise(vec3 p, vec3 n) {
	vec3 w = pow(abs(n), vec3(4.0));
	w /= (w.x + w.y + w.z);
	return texture(detail_noise, p.yz).r * w.x + texture(detail_noise, p.xz).r * w.y + texture(detail_noise, p.xy).r * w.z;
}

void fragment() {
	vec3 c = pow(COLOR.rgb, vec3(2.2)); // authored in sRGB
	float weather = UV2.x;
	float coarse = tri_noise(v_world * coarse_scale, v_wnormal);
	float fine = tri_noise(v_world * fine_scale, v_wnormal);
	float micro = tri_noise(v_world * fine_scale * 4.7, v_wnormal);
	// Pale exterior paint (the pod's ivory): albedo luminance over paint_luma on weathered, non-metal faces.
	float paint = smoothstep(paint_luma.x, paint_luma.y, dot(c, vec3(0.2126, 0.7152, 0.0722)))
		* smoothstep(paint_weather.x, paint_weather.y, weather) * (1.0 - smoothstep(0.1, 0.4, UV.y));
	float clean = 1.0 - paint * paint_clean;
	// Grime: mottled dirt everywhere (less indoors), heavier in the low areas of the coarse noise.
	float grime = smoothstep(0.35, 0.75, coarse * 0.7 + fine * 0.3) * grime_strength * (0.35 + 0.65 * weather);
	grime *= mix(1.0, clean, 0.5);
	c = mix(c, c * grime_color * 2.2, grime);
	// Scorch: blooms of soot rising from the ground on the outside, ragged edges from the fine noise.
	float rise = 1.0 - smoothstep(scorch_height.x, scorch_height.y, v_height + (fine - 0.5) * 0.6);
	float bloom = smoothstep(0.55, 0.8, coarse + (fine - 0.5) * 0.35);
	float scorch = clamp(rise * 0.8 + bloom * 0.25, 0.0, 1.0) * scorch_strength * weather;
	c = mix(c, scorch_color, scorch);
	float pale = paint * (1.0 - scorch);
	// Streaks running down vertical faces (fainter on paint, which stays clean apart from the scorch).
	float streak = texture(detail_noise, vec2(v_world.x * 3.1 + v_world.z * 2.3, v_world.y * 0.18)).r;
	float vertical = 1.0 - abs(v_wnormal.y);
	c *= 1.0 - smoothstep(0.55, 0.8, streak) * 0.2 * vertical * weather * clean;
	ALBEDO = c * (1.0 + (micro - 0.5) * 0.16 * clean);
	// Bright scratches belong to bare metal: on paint they read as polished aluminium.
	float scratches = smoothstep(0.62, 0.78, micro) * scratch_strength * (1.0 - pale);
	float rough = clamp(UV.x + (fine - 0.5) * 0.25 + scorch * 0.35 - scratches * (1.0 - scorch), 0.04, 1.0);
	ROUGHNESS = mix(rough, max(rough, paint_roughness), pale);
	METALLIC = clamp(UV.y * (1.0 - scorch * 0.7), 0.0, 1.0);
	ALBEDO *= 1.0 - glow_paint_dim * smoothstep(0.02, 0.12, COLOR.a);
	ALBEDO *= 1.0 - dead * smoothstep(0.02, 0.12, COLOR.a);
	EMISSION = pow(COLOR.rgb, vec3(2.2)) * COLOR.a * glow_energy * glow;
	EMISSION += ALBEDO * paint_shade_tint * paint_shade_lift * pale * mix(1.0, night_lift, night);
	SPECULAR = mix(0.5, paint_specular, pale);
}
