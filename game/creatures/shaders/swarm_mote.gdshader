shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
// Glimmer swarm motes: camera-facing soft dots added on top of the scene. Their on-screen size is
// clamped between min_pixels and max_pixels, so a far swarm still reads as points of light at dusk and a
// swarm around your head never fills the screen with big overlapping quads (bounded overdraw).
// MultiMesh: per-instance COLOR = tint (alpha = brightness); the mesh is a 1 x 1 quad.

uniform vec3 tint : source_color = vec3(0.45, 1.0, 0.7);
uniform float energy = 1.5;
uniform float world_size = 0.09;
uniform float min_pixels = 3.0;
uniform float max_pixels = 26.0;
uniform float twinkle_speed = 7.0;
uniform float twinkle = 0.35;
uniform float core_sharpness = 14.0;
uniform float halo = 0.35;

varying float v_bright;

void vertex() {
	vec4 center = MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0);
	// Metres per pixel at this depth.
	float m_per_px = 2.0 * max(-center.z, 0.05) / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	float size = clamp(world_size, min_pixels * m_per_px, max_pixels * m_per_px);
	POSITION = PROJECTION_MATRIX * (center + vec4(VERTEX.xy * size, 0.0, 0.0));
	float seed = float(INSTANCE_ID) * 1.618;
	v_bright = COLOR.a * (1.0 - twinkle + twinkle * (0.5 + 0.5 * sin(TIME * twinkle_speed + seed * 6.283)));
}

void fragment() {
	vec2 d = UV * 2.0 - 1.0;
	float r2 = dot(d, d);
	// Bright core plus a soft halo, fading to zero at the quad's edge.
	float glow = exp(-r2 * core_sharpness) * 2.0 + max(0.0, 1.0 - r2) * halo;
	ALBEDO = tint * COLOR.rgb * glow * energy * v_bright;
}
