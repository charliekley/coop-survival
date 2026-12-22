shader_type spatial;
render_mode cull_back;
// Vehicles from tools/blender/vehicles.py. Same vertex data as prop.gdshader (COLOR = sRGB albedo x AO, alpha
// = glow; UV = roughness, metallic; UV2.x = weathering), but the grime is fixed to the body: world-space noise
// would crawl over anything that moves. Dust gathers low down and grows while driving.

uniform sampler2D detail_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 dust_color : source_color = vec3(0.36, 0.33, 0.28);
uniform vec3 grime_color : source_color = vec3(0.23, 0.22, 0.2);
uniform float glow_energy = 3.0;
uniform float shade_lift = 0.35;
// 0 by day .. 1 at night: the shade lift goes with the daylight (VehicleVisual.set_night).
uniform float night = 0.0;
// Lit parts' own paint is darker, so screens and lamps keep their colour in direct sun (prop.gdshader).
uniform float glow_paint_dim = 0.72;
// 0..1: lamps on (headlight eyes are the brightest glow), screens lit.
instance uniform float glow = 1.0;
instance uniform float dust = 0.35;

varying vec3 v_local;
varying vec3 v_normal;

void vertex() {
	v_local = VERTEX;
	v_normal = NORMAL;
}

float tri_noise(vec3 p, vec3 n) {
	vec3 w = pow(abs(n), vec3(4.0));
	w /= max(w.x + w.y + w.z, 0.001);
	return texture(detail_noise, p.yz).r * w.x + texture(detail_noise, p.xz).r * w.y + texture(detail_noise, p.xy).r * w.z;
}

void fragment() {
	vec3 c = pow(COLOR.rgb, vec3(2.2));
	float weather = UV2.x;
	vec3 n = normalize(v_normal);
	float coarse = tri_noise(v_local * 0.5 + 0.37, n);
	float fine = tri_noise(v_local * 2.3, n);
	float pale = smoothstep(0.22, 0.42, dot(c, vec3(0.2126, 0.7152, 0.0722))) * (1.0 - smoothstep(0.1, 0.4, UV.y));
	c = mix(c, c * grime_color * 2.4, smoothstep(0.42, 0.78, coarse * 0.7 + fine * 0.3) * 0.3 * weather);
	// Chipped paint shows primer in the finest noise.
	float chips = smoothstep(0.74, 0.8, fine) * weather * (1.0 - UV.y);
	c = mix(c, c * 0.45, chips * 0.5);
	float low = 1.0 - smoothstep(0.25, 1.25, v_local.y + (coarse - 0.5) * 0.7);
	float settled = max(low, max(0.0, n.y - 0.3) * 0.45);
	float cover = clamp(settled * dust * (0.55 + fine * 0.9), 0.0, 0.85) * (1.0 - COLOR.a);
	c = mix(c, dust_color, cover);
	ALBEDO = c * (1.0 - glow_paint_dim * smoothstep(0.02, 0.12, COLOR.a));
	ROUGHNESS = clamp(mix(UV.x + (fine - 0.5) * 0.2, 0.95, cover), 0.05, 1.0);
	METALLIC = UV.y * (1.0 - cover);
	SPECULAR = mix(0.5, 0.25, pale);
	EMISSION = pow(COLOR.rgb, vec3(2.2)) * COLOR.a * glow_energy * glow + c * shade_lift * pale * (1.0 - night);
}
