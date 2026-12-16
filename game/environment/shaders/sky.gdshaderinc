// Shared body of sky.gdshader (twinkling stars: uses TIME, so Godot re-filters the sky's radiance
// map every frame) and sky_static.gdshader (no TIME: the radiance map is only rebuilt when SkyDirector
// changes a uniform). The graphics preset picks one (GraphicsPresetData.sky_twinkle).
// Alien sky: amber sun, two moons with phases, stars at night, sunset band. Driven by uniforms
// set from SkyDirector (directions are world-space unit vectors pointing AT the body).

uniform sampler2D sky_noise : filter_linear_mipmap, repeat_enable;
uniform bool sky_detail = false;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 moon_dir = vec3(0.0, -1.0, 0.0);
uniform vec3 moon2_dir = vec3(0.0, -1.0, 0.0);
uniform float day_amount : hint_range(0.0, 1.0) = 1.0;
uniform float twilight_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec3 top_day : source_color = vec3(0.09, 0.3, 0.52);
uniform vec3 horizon_day : source_color = vec3(0.93, 0.74, 0.6);
uniform vec3 top_night : source_color = vec3(0.012, 0.015, 0.06);
uniform vec3 horizon_night : source_color = vec3(0.07, 0.07, 0.2);
uniform vec3 ground_color : source_color = vec3(0.08, 0.07, 0.14);
uniform vec3 sunset_color : source_color = vec3(1.0, 0.38, 0.22);
uniform vec3 sun_color : source_color = vec3(1.0, 0.78, 0.45);
uniform vec3 moon_color : source_color = vec3(0.85, 0.9, 1.0);
uniform vec3 moon2_color : source_color = vec3(0.55, 1.0, 0.85);
uniform float sun_radius = 0.045;
uniform float moon_radius = 0.085;
uniform float moon2_radius = 0.035;
uniform float star_density : hint_range(0.0, 1.0) = 0.965;
uniform float star_brightness = 1.4;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(hash13(i), hash13(i + vec3(1, 0, 0)), f.x), mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), f.x), f.y);
	float b = mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), f.x), mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), f.x), f.y);
	return mix(a, b, f.z);
}

// Returns (coverage, lighting) of a moon disc at the given direction.
vec2 moon_disc(vec3 dir, vec3 mdir, float radius, vec3 sdir) {
	float dp = dot(dir, mdir);
	if (dp < 0.9) {
		return vec2(0.0);
	}
	float ang = acos(clamp(dp, -1.0, 1.0));
	float cover = smoothstep(radius, radius * 0.92, ang);
	if (cover <= 0.0) {
		return vec2(0.0);
	}
	vec3 t = normalize(cross(mdir, abs(mdir.y) > 0.99 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0)));
	vec3 b = cross(t, mdir);
	vec3 off = dir - mdir * dp;
	vec2 uv = vec2(dot(off, t), dot(off, b)) / sin(radius);
	float z = sqrt(max(0.0, 1.0 - dot(uv, uv)));
	vec3 n = -mdir * z + t * uv.x + b * uv.y;
	float lit = smoothstep(-0.15, 0.35, dot(n, sdir));
	float surface = 0.7 + 0.3 * vnoise(vec3(uv * 4.5, 1.7)) + 0.15 * vnoise(vec3(uv * 11.0, 4.1));
	return vec2(cover, mix(0.06, 1.0, lit) * surface);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float h = dir.y;
	float up = clamp(h, 0.0, 1.0);

	vec3 day_col = mix(horizon_day, top_day, pow(up, 0.32));
	vec3 night_col = mix(horizon_night, top_night, pow(up, 0.5));
	vec3 col = mix(night_col, day_col, day_amount);

	float sd = max(dot(dir, sun_dir), 0.0);
	float band = pow(sd, 3.0) * twilight_amount * exp(-abs(h) * 4.0);
	col += sunset_color * band * 1.2;
	col += sun_color * pow(sd, 48.0) * 0.35 * (0.3 + day_amount);

	float sun_disc = smoothstep(cos(sun_radius * 1.15), cos(sun_radius), dot(dir, sun_dir));
	col = mix(col, sun_color * 5.0, sun_disc * step(-0.02, h));

	float night = 1.0 - day_amount;
	// Broad atmospheric bands. Use the existing stepped solar direction for slow drift.
	// Skip the radiance cubemap so these wisps never add noise to ambient lighting.
	if (!AT_CUBEMAP_PASS && h > 0.0) {
		vec2 projected = dir.xz / (0.19 + h);
		vec2 uv = projected * vec2(0.14, 0.28) + sun_dir.xz * 0.052;
		float field = textureLod(sky_noise, uv, 0.7).r;
		float fringe = sky_detail ? textureLod(sky_noise, uv * 2.7 + 0.18, 0.9).r : field;
		float cloud = smoothstep(0.49, 0.79, field * 0.74 + fringe * 0.26) * smoothstep(0.03, 0.31, h);
		vec3 vapour = mix(vec3(0.85, 0.85, 0.91), sunset_color * 1.35, twilight_amount);
		col = mix(col, vapour, cloud * day_amount * (0.22 + sd * 0.25));
		if (night > 0.01) {
			// Two folded auroral curtains, with a fine vertical comb at high detail.
			float ribbon = h - 0.47 + dir.x * 0.17 + 0.075 * sin(8.0 * dir.x + 3.0 * dir.z) + (field - 0.5) * 0.14;
			float rays = sky_detail ? textureLod(sky_noise, dir.xz * 2.6, 0.6).r : 0.5;
			float veil = exp(-abs(ribbon) * 8.0) * smoothstep(-0.025, 0.01, ribbon);
			veil += 0.4 * exp(-abs(ribbon + 0.085) * 32.0);
			col += mix(vec3(0.025, 0.47, 0.36), vec3(0.21, 0.08, 0.46), smoothstep(0.0, 0.18, ribbon))
				* veil * (0.22 + rays * rays) * night * night;
		}
	}
	float moon_vis = mix(0.35, 1.0, night);
	vec2 m1 = moon_disc(dir, moon_dir, moon_radius, sun_dir);
	col = mix(col, moon_color * m1.y * 1.6, m1.x * moon_vis);
	vec2 m2 = moon_disc(dir, moon2_dir, moon2_radius, sun_dir);
	col = mix(col, moon2_color * m2.y * 1.5, m2.x * moon_vis);
	col += moon_color * pow(max(dot(dir, moon_dir), 0.0), 120.0) * 0.25 * night;

	// Stars: jittered point per grid cell, twinkling.
	vec3 sp = dir * 140.0;
	vec3 cell = floor(sp);
	float r = hash13(cell);
	if (night > 0.001 && r > star_density && h > 0.0) {
		vec3 jit = vec3(hash13(cell + 7.1), hash13(cell + 13.7), hash13(cell + 29.3));
		float d = length(fract(sp) - jit * 0.6 - 0.2);
		float s = smoothstep(0.16, 0.0, d);
#ifdef STAR_TWINKLE
		float tw = 0.7 + 0.3 * sin(TIME * (1.5 + r * 6.0) + r * 100.0);
#else
		float tw = 0.7 + 0.3 * sin(r * 100.0);
#endif
		vec3 tint = mix(vec3(0.8, 0.9, 1.0), vec3(1.0, 0.8, 0.9), hash13(cell + 3.3));
		col += tint * s * tw * star_brightness * night * night * smoothstep(0.0, 0.15, h) * (1.0 - m1.x);
	}

	float below = smoothstep(0.0, -0.12, h);
	COLOR = mix(col, ground_color * (0.3 + 0.7 * day_amount) + horizon_night * 0.3, below);
}
