shader_type spatial;
// Player spacesuit (assets/models/player/suit.glb). The TRELLIS texture is the base colour; the mask
// (tools/blender/suit_rig.py) marks the orange accent bands (red) and the visor (green). Accent texels
// get the player's suit colour: hue from accent_color, saturation and brightness scaled by how far
// accent_color is from the painted reference orange, so the texture's shading and scuffs stay.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D mask_tex : hint_default_black, filter_linear, repeat_disable;
uniform vec3 accent_color : source_color = vec3(0.93, 0.45, 0.15);
uniform vec3 accent_reference : source_color = vec3(0.93, 0.45, 0.15);
uniform float suit_roughness : hint_range(0.0, 1.0) = 0.72;
uniform float visor_roughness : hint_range(0.0, 1.0) = 0.12;
uniform float visor_metallic : hint_range(0.0, 1.0) = 0.35;
uniform float visor_darken : hint_range(0.0, 1.0) = 0.6;

vec3 rgb2hsv(vec3 c) {
	vec4 k = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, k.wz), vec4(c.gb, k.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	float e = 1.0e-10;
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}

vec3 hsv2rgb(vec3 c) {
	vec3 p = abs(fract(c.xxx + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
	return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
}

void fragment() {
	vec3 base = texture(albedo_tex, UV).rgb;
	vec2 mask = texture(mask_tex, UV).rg;
	vec3 src = rgb2hsv(base);
	vec3 ref = rgb2hsv(accent_reference);
	vec3 tgt = rgb2hsv(accent_color);
	float sat = clamp(src.y * tgt.y / max(ref.y, 0.001), 0.0, 1.0);
	float val = clamp(src.z * tgt.z / max(ref.z, 0.001), 0.0, 1.0);
	vec3 accent = hsv2rgb(vec3(tgt.x, sat, val));
	vec3 col = mix(base, accent, mask.r);
	col = mix(col, col * visor_darken, mask.g);
	ALBEDO = col;
	ROUGHNESS = mix(suit_roughness, visor_roughness, mask.g);
	METALLIC = visor_metallic * mask.g;
	SPECULAR = 0.5;
}
