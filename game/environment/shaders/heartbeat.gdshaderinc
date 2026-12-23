// The planet's heartbeat (GameEnvironment / Heartbeat): every beat a soft ring of light rolls outward
// from the origin (the monolith) at pulse_speed. pulse_time = seconds since the beat left the origin
// (a large value while idle). Same envelope as Heartbeat.envelope() on the CPU.

uniform float pulse_time = 1000.0;
uniform vec3 pulse_origin = vec3(0.0);
uniform float pulse_speed = 45.0;
uniform float pulse_attack = 0.35;
uniform float pulse_decay = 0.9;
uniform float pulse_gain = 0.0;

float heartbeat_pulse(vec3 world_pos) {
	float t = pulse_time - distance(world_pos.xz, pulse_origin.xz) / pulse_speed;
	if (t <= 0.0 || pulse_gain <= 0.0) {
		return 0.0;
	}
	float rise = smoothstep(0.0, pulse_attack, t);
	return rise * exp(-max(t - pulse_attack, 0.0) / pulse_decay) * pulse_gain;
}
