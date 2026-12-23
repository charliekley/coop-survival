shader_type spatial;
#include "res://game/environment/shaders/heartbeat.gdshaderinc"
uniform sampler2D grain_map : repeat_enable, filter_linear_mipmap;
uniform vec3 seam_color : source_color;
uniform float crystal = 0.;
uniform float warmth = 0.;
uniform float glow = 0.;
uniform float glow_floor = 0.;
uniform float roughness = .6;
// Ore dusted through the bare stone (the seams themselves are modelled and painted).
uniform float stain : hint_range(0., 1.) = .22;
varying vec3 stone;
varying float pulse;
varying float close_detail;

void vertex(){
	stone = VERTEX;
	pulse = heartbeat_pulse(MODEL_MATRIX[3].xyz);
	close_detail = 1.-smoothstep(10.,27.,distance(CAMERA_POSITION_WORLD,MODEL_MATRIX[3].xyz));
}

void fragment(){
	vec3 base = pow(COLOR.rgb,vec3(2.2));
	float exposed = smoothstep(.08,.47,max(max(base.r,base.g),base.b));
	float g = max(glow,glow_floor)+pulse;
	float rim = pow(1.-clamp(dot(NORMAL,VIEW),0.,1.),3.);
	ALBEDO = base;
	EMISSION = base*COLOR.a*g*.57;
	METALLIC = .12;
	ROUGHNESS = roughness;
	if(close_detail>0.){
		vec2 p = stone.xy + stone.z*vec2(-.61,.72);
		vec2 q = stone.yz + stone.x*vec2(.31,.86);
		float mass = texture(grain_map,p*.47).r;
		float grit = texture(grain_map,q*5.8).r;
		float band = texture(grain_map,p*vec2(.65,2.5)+mass*.07).r;
		float cut = texture(grain_map,q*.87+vec2(.06*mass,.026*band)).r;
		float ridge = abs(cut-.51+.08*(band-.5));
		float fissure = 1.-smoothstep(.004,.019,ridge);
		float vein = 1.-smoothstep(.017,.071,ridge);
		float cluster = smoothstep(.42,.76,mass*.53+band*.32+grit*.15);
		float layer = .5+.5*sin(stone.y*87.+stone.x*12.+mass*19.);
		float grain = .55+grit*.63+band*.27+layer*.095;
		vec3 rock = (base*.75+vec3(.042,.047,.055))*grain;
		vec3 facets = mix(base,seam_color,.17)*(.62+.43*mass+.26*grit);
		float cleave = crystal*exposed;
		facets += seam_color*(.32*rim+.12*layer)*cleave;
		vec3 c = mix(rock,facets,exposed);
		float trace = clamp(vein*(.27+cluster*.8)+cluster*.46,0.,1.)*mix(stain,.6,exposed);
		c = mix(c,seam_color*grain,trace*(1.-.66*cleave));
		c *= 1.-fissure*.5;
		c += vec3(.26,.29,.31)*step(.79,grit)*(.3+.7*cluster);
		float contact = smoothstep(-.06,.19,stone.y+mass*.045);
		ALBEDO = mix(base,c*(.56+.44*contact),close_detail);
		ROUGHNESS = mix(roughness,clamp(roughness+.32*(grit-.5)+.28*fissure-.18*cluster,.13,.98),close_detail);
		METALLIC += close_detail*(1.-crystal)*(.16+.38*trace);
		EMISSION += close_detail*seam_color*((fissure*(.07+warmth*1.65)+trace*.11)*mix(stain,1.,exposed)+g*cleave*.31*COLOR.a);
	}
}
