// Shared wind (grass, flora): one steady direction with gusts that roll downwind across the world.
// EnvMaterials.set_wind() feeds every material the same values; storms raise wind_strength.
// wind_bend() is the horizontal tip offset per unit of sway (about 1 in a normal breeze).

uniform vec2 wind_dir = vec2(0.8, 0.6);
uniform float wind_strength = 1.0;
uniform float wind_gust_strength = 0.8;
uniform float wind_gust_frequency = 0.025;
uniform float wind_gust_speed = 6.0;
uniform sampler2D wind_noise : filter_linear, repeat_enable;

// `phase` de-synchronises neighbours (a per-plant / per-blade random times TAU).
vec2 wind_bend(vec2 xz, float phase) {
	vec2 d = normalize(wind_dir);
	float g = textureLod(wind_noise, (xz - d * TIME * wind_gust_speed) * wind_gust_frequency, 0.0).r;
	float gust = smoothstep(0.35, 0.8, g);
	float s = wind_strength * (0.35 + gust * wind_gust_strength);
	float flutter = sin(TIME * (1.6 + gust * 1.4) + phase + dot(xz, d) * 0.35);
	vec2 side = vec2(-d.y, d.x) * sin(TIME * 2.3 + phase * 1.7) * 0.25;
	return (d * (0.65 + 0.35 * flutter) + side) * s;
}
