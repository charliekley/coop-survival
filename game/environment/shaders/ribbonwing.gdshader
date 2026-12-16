shader_type spatial;
render_mode cull_disabled, shadows_disabled;
uniform float night = 0.;
uniform float wind = 0.;
varying vec3 pigment;
varying float lamp;

void vertex() {
	vec4 seed = INSTANCE_CUSTOM;
	float phase = seed.x*6.283185;
	float turn = TIME*(.52+.43*seed.y)+phase;
	float beat = TIME*(24.+seed.z*14.)+phase;
	float glide = smoothstep(-.7,.4,sin(turn*2.));
	float flap = .32 + sin(beat)*(.38+.58*glide);
	vec3 v = VERTEX;
	v.y += abs(v.x)*sin(flap);
	v.x *= cos(flap);
	// Orbit with heading tangent to the path. Body faces local -Z.
	float c = cos(turn);
	float s = sin(turn);
	vec3 offset = vec3(c*(.62+seed.z),.24*sin(turn*2.3)+.06*sin(beat*.5),s*(.62+seed.z));
	offset.y -= wind*.4;
	vec3 center = MODEL_MATRIX[3].xyz + offset;
	float d = distance(center,CAMERA_POSITION_WORLD);
	float scale = (1.-smoothstep(7.,10.,d))*smoothstep(.26,.85,d)*(.8+.55*seed.w);
	v.xz = mat2(vec2(-c,-s),vec2(s,-c))*v.xz;
	VERTEX = v*scale+offset;
	pigment = mix(vec3(.08,.81,.69),vec3(.99,.44,.075),step(.5,seed.w));
	lamp = (.65+.35*cos(turn*3.))*night;
}
void fragment() {
	float edge = smoothstep(.78,.87,UV.x);
	float band = smoothstep(.47,.56,UV.x)-smoothstep(.58,.65,UV.x);
	vec3 dye = mix(pigment,vec3(.014,.028,.065),edge);
	dye = mix(dye,vec3(1.,.93,.51),band);
	float spot = length((UV-vec2(.69,.297))*vec2(1.,1.75));
	dye = mix(dye,vec3(.016,.058,.115),1.-smoothstep(.104,.124,spot));
	dye = mix(dye,vec3(.53,1.,.91),1.-smoothstep(.048,.067,spot));
	float rib = abs(sin(atan(UV.y-.49,UV.x+.01)*14.));
	dye *= .73+.27*smoothstep(.0,.13,rib);
	if(UV.y<.0) dye = vec3(.047,.026,.09);
	ALBEDO = dye;
	EMISSION = dye*(.25+lamp*1.5)+vec3(.38,1.,.74)*float(UV.y<-.5)*lamp*2.;
	ROUGHNESS = .65;
}
