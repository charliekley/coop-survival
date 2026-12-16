shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
uniform int kind = 0;
varying float strength;
varying vec3 tint;

void vertex(){
	vec4 seed = INSTANCE_CUSTOM;
	vec3 center = MODEL_MATRIX[3].xyz;
	float phase = seed.w*6.28318;
	float size = 0.0;
	if(kind==2){
		float life = fract(seed.y+TIME*.154);
		float a = TIME*3.8+phase+life*2.2;
		float r = (.18+life*.92)*(.55+seed.z*.63);
		center += vec3(cos(a)*r + life*life*1.35+sin(TIME*.46)*1.25,life*4.65,sin(a)*r);
		size = .65+life*1.45;
		tint = mix(vec3(.6,.31,.13),vec3(.99,.75,.43),seed.x);
		strength = .36*(1.0-smoothstep(.42,1.,life))*(.62+.38*cos(TIME*.31));
	} else {
		bool spore = kind==0;
		vec3 span = vec3(17.,8.,17.);
		vec3 flow = vec3(.47*TIME, TIME*(spore?.13:-.32), .12*TIME);
		flow += vec3(sin(TIME*.83+phase),cos(TIME*.68+phase),sin(TIME*.57+phase))*.38;
		vec3 local = mod(seed.xyz*span+flow-CAMERA_POSITION_WORLD+span*.5,span)-span*.5;
		center = CAMERA_POSITION_WORLD+local;
		float d = length(local);
		strength = smoothstep(.55,1.6,d)*(1.-smoothstep(5.,8.5,d))*(1.-smoothstep(3.,4.,abs(local.y)));
		size = (spore?.19:.056)*(.46+.54*seed.w);
		tint = spore?mix(vec3(.27,1.,.75),vec3(1.,.92,.35),seed.z):mix(vec3(.12,.07,.05),vec3(.85,.65,.44),seed.x);
		strength *= .8+.2*sin(TIME*1.8+phase);
	}
	VERTEX.xy *= size;
	MODELVIEW_MATRIX = VIEW_MATRIX*mat4(INV_VIEW_MATRIX[0],INV_VIEW_MATRIX[1],INV_VIEW_MATRIX[2],vec4(center,1.));
}
void fragment(){
	float r = length(UV-.5)*2.;
	float halo = 1.-smoothstep(.0,1.,r);
	ALBEDO = tint;
	ALPHA = strength*(kind==0 ? .28*halo+.72*(1.-smoothstep(.08,.28,r)) : halo);
}
