shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
// Camera-wrapped motes and columns (AmbientDrift). `kind` is WeatherSpec.Motes: 0 spores, 1 ash,
// 2 dust devil, 3 rain, 4 static flecks, 5 cave silt; 6 = light shafts along `axis`.
uniform int kind = 0;
uniform float fade = 1.0;
uniform vec3 axis = vec3(0.0, 1.0, 0.0);
varying float strength;
varying vec3 tint;

void vertex(){
	vec4 seed = INSTANCE_CUSTOM;
	vec3 center = MODEL_MATRIX[3].xyz;
	float phase = seed.w*6.28318;
	float size = 0.0;
	// Streaks and shafts stretch along this direction (length = half extent); others face the camera.
	vec3 along = vec3(0.0);
	if(kind==2){
		float life = fract(seed.y+TIME*.154);
		float a = TIME*3.8+phase+life*2.2;
		float r = (.18+life*.92)*(.55+seed.z*.63);
		center += vec3(cos(a)*r + life*life*1.35+sin(TIME*.46)*1.25,life*4.65,sin(a)*r);
		size = .65+life*1.45;
		tint = mix(vec3(.6,.31,.13),vec3(.99,.75,.43),seed.x);
		strength = .36*(1.0-smoothstep(.42,1.,life))*(.62+.38*cos(TIME*.31));
	} else if(kind==6){
		// Slow, world-anchored shafts; they breathe as clouds pass and vanish when you walk into them.
		float span = 52.0;
		vec2 flat_pos = mod(seed.xy*span+vec2(.35,.2)*TIME-CAMERA_POSITION_WORLD.xz+span*.5,vec2(span))-span*.5;
		center = CAMERA_POSITION_WORLD+vec3(flat_pos.x,6.0,flat_pos.y);
		float d = length(flat_pos);
		strength = smoothstep(5.,12.,d)*(1.-smoothstep(18.,26.,d))*(.1+.1*sin(TIME*.21+phase));
		size = 1.6+seed.z*2.2;
		along = axis*17.0;
		tint = vec3(1.,.93,.78);
	} else {
		vec3 span = vec3(17.,8.,17.);
		vec3 flow;
		float jitter = .38;
		if(kind==3){
			flow = vec3(1.1*TIME,-(8.2+seed.w*1.6)*TIME,.4*TIME);
			jitter = 0.0;
		} else if(kind==4){
			flow = vec3((1.6+seed.w)*TIME,-.12*TIME,.7*TIME);
			jitter = .16;
		} else if(kind==5){
			flow = vec3(.05*TIME,-.06*TIME,.03*TIME);
		} else {
			flow = vec3(.47*TIME,TIME*(kind==0?.13:-.32),.12*TIME);
		}
		flow += vec3(sin(TIME*.83+phase),cos(TIME*.68+phase),sin(TIME*.57+phase))*jitter;
		vec3 local = mod(seed.xyz*span+flow-CAMERA_POSITION_WORLD+span*.5,span)-span*.5;
		center = CAMERA_POSITION_WORLD+local;
		float d = length(local);
		strength = smoothstep(.55,1.6,d)*(1.-smoothstep(5.,8.5,d))*(1.-smoothstep(3.,4.,abs(local.y)));
		if(kind==3){
			size = .013;
			along = normalize(vec3(1.1,-9.0,.4))*(.24+.12*seed.x);
			tint = vec3(.8,.9,.96);
			strength *= .8;
		} else if(kind==4){
			// Charged frost: tiny flecks that snap bright for an instant.
			float snap = step(.965,fract(sin(floor(TIME*9.0+seed.w*40.0)*12.9898+seed.x*78.2)*43758.5));
			size = .042+.03*seed.w+snap*.04;
			tint = mix(vec3(.78,.83,1.),vec3(.95,.98,1.),snap);
			strength *= .75+snap*.25;
		} else if(kind==5){
			size = .035+.03*seed.w;
			tint = mix(vec3(.5,.62,.74),vec3(.65,.9,.95),seed.z);
			strength *= .5;
		} else {
			bool spore = kind==0;
			size = (spore?.19:.056)*(.46+.54*seed.w);
			tint = spore?mix(vec3(.27,1.,.75),vec3(1.,.92,.35),seed.z):mix(vec3(.12,.07,.05),vec3(.85,.65,.44),seed.x);
			strength *= .8+.2*sin(TIME*1.8+phase);
		}
	}
	strength *= fade;
	if(dot(along,along)>0.0){
		vec3 side = normalize(cross(along,CAMERA_POSITION_WORLD-center)+vec3(1e-5));
		VERTEX = center+side*VERTEX.x*size+along*VERTEX.y*2.0;
		MODELVIEW_MATRIX = VIEW_MATRIX;
	} else {
		VERTEX.xy *= size;
		MODELVIEW_MATRIX = VIEW_MATRIX*mat4(INV_VIEW_MATRIX[0],INV_VIEW_MATRIX[1],INV_VIEW_MATRIX[2],vec4(center,1.));
	}
}
void fragment(){
	float r = length(UV-.5)*2.;
	float halo = 1.-smoothstep(.0,1.,r);
	ALBEDO = tint;
	if(kind==3){
		ALPHA = strength*(1.-abs(UV.y-.5)*2.);
	} else if(kind==6){
		float across = 1.-abs(UV.x-.5)*2.;
		ALPHA = strength*across*across*smoothstep(0.,.35,UV.y)*(1.-smoothstep(.65,1.,UV.y));
	} else {
		ALPHA = strength*(kind==0 ? .28*halo+.72*(1.-smoothstep(.08,.28,r)) : halo);
	}
}
