shader_type canvas_item;
// The drone's picture breaking up as the link fades: soft grain and a few drifting bands. Changes eight times
// a second and never goes to full white, so it does not strobe.

uniform float strength : hint_range(0.0, 1.0) = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	float tick = floor(TIME * 8.0);
	vec2 cell = floor(FRAGCOORD.xy / 3.0);
	float grain = hash(cell + mod(tick, 64.0) * 7.3);
	float band = step(0.86, hash(vec2(floor(UV.y * 46.0), mod(tick, 97.0))));
	float a = strength * (grain * 0.5 + band * 0.28);
	COLOR = vec4(vec3(0.42 + grain * 0.22) * vec3(0.9, 1.0, 1.02), clamp(a, 0.0, 0.62));
}
