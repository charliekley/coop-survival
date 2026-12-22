shader_type spatial;
uniform sampler2D wear : filter_linear_mipmap, repeat_enable;
// 0 by day .. 1 at night (SalvageModel.set_night): most of the shade lift goes with the daylight.
uniform float night = 0.;
varying vec3 chassis;

void vertex(){
	chassis = VERTEX;
}

void fragment(){
	vec3 c = pow(COLOR.rgb,vec3(2.2));
	vec2 pos = chassis.xy + chassis.z * vec2(.63,.42);
	vec2 p = UV;
	float field = texture(wear,pos*.49).r;
	float flecks = texture(wear,pos*3.75).r;
	float grain = texture(wear,pos*13.).r;
	float drag = texture(wear,pos*vec2(5.1,.3)).r;
	float paint = smoothstep(.47,.63,field*.48+flecks*.27+grain*.25);
	float seam = min(min(p.x,p.y),min(1.-p.x,1.-p.y));
	float rim = 1.-smoothstep(.002,.028,seam);
	float spall = smoothstep(.61,.69,grain*.34+flecks*.35+field*.31+rim*.22);
	float heat = (1.-smoothstep(.03,.65,chassis.y+field*.28))*.5;
	float streak = smoothstep(.52,.84,drag)*(.05+.14*paint);
	float kind = floor(UV2.x+.5);
	if (kind == 9.){
		float diamond = abs(fract((pos.x+pos.y)*4.)-.5)+abs(fract((pos.y-pos.x)*4.)-.5);
		c *= .45+.65*smoothstep(.05,.58,diamond);
		heat *= .2;
	}
	vec3 lit = vec3(0.);
	float metal = .12;
	float rough = .66;
	if (kind == 1.) {
		// Retroreflective caution tape on the service hatches.
		c = mix(vec3(.017,.022,.026),vec3(1.,.268,.024),step(.52,fract(p.x*8.+p.y*.53)));
	} else if(kind == 2.) {
		// Indium cells, busbars, and hairline faults. Work in each panel's own UV frame.
		vec2 f = fract(p * vec2(4.,6.));
		vec2 d = min(f,1.-f);
		float bus = step(min(d.x,d.y),.023) + .43 * step(fract(f.y*9.),.055);
		c = mix(vec3(.012,.029,.11),vec3(.035,.16,.28),field);
		c += vec3(.28,.38,.42)*bus;
		vec2 crack = p-vec2(.68,.4);
		float angle = atan(crack.y,crack.x);
		float hair = abs(sin(angle*4.0+flecks*.16+length(crack)*1.8));
		c += vec3(.4,.56,.61) * (1.-smoothstep(.002,.008,hair*length(crack))) * (1.-smoothstep(.09,.4,length(crack)));
		lit = c*.52; rough=.34;
		metal=.54;
		spall *= .25;
	} else if(kind == 3.) {
		// Surviving reader strip, with intermittent losses on individual rows.
		float segment = step(.11,fract(p.x*15.));
		float scan = .68+.32*sin(p.y*58.+TIME*2.);
		float live = .64+.24*sin(TIME*2.8+MODEL_MATRIX[3].x)+.12*segment;
		lit=c*live*(.5+.4*scan);
		c *= .24;
		spall *= .2;
	} else if(kind == 4.) {
		// Printed service identifier: bracketed data bars and a single long index mark.
		float bars = step(.51,fract(p.x*17.)) * step(.12,p.y) * step(p.y,.67);
		c = mix(c,vec3(.012,.029,.041),max(bars,step(.8,p.y)));
	}
	// Heat staining follows the edges of the remaining insulating tiles.
	if(kind == 5.){
		float charred = smoothstep(.14,.84,field*.62+drag*.38);
		c = mix(c, vec3(.033,.018,.022),charred);
		lit = vec3(1.,.16,.019)*(.32+.22*sin(TIME*1.7+pos.y))*smoothstep(.35,.67,grain);
		rough = .87;
	} else if(kind == 6.){
		// Bioluminescent cap tissue with radial gills and mottled edges.
		float gill = .5+.5*sin(atan(p.y-.5,p.x-.5)*29.+flecks*.6);
		c *= .64+.48*gill;
		lit = c*(.35+.58*gill+.24*sin(TIME*1.6+chassis.y*6.));
		spall = 0.; metal = 0.; rough = .38;
	} else if(kind == 7.){
		// Alien seam: a hairline flush in the stone, lit just enough to follow. A slow wave travels up it.
		float wave = .5+.5*cos(chassis.y*5.-TIME*1.8);
		lit = c*(.3+.3*pow(wave,4.));
		c *= .3;
		metal = 0.; rough = .4; spall = 0.; heat = 0.; paint = 0.;
	} else if(kind == 8.){
		// Alien stone (livery.gd STONE): one matte mass with a pale grain, no chips and no rust.
		c = mix(c,vec3(.087,.096,.141),.55*smoothstep(.5,.8,field+.12*flecks));
		metal=.05; rough=.62; spall=0.; heat*=.5;
	}
	if(kind == 10.){
		// A horizontal print of the sea at sunset, with a distant headland.
		vec3 sky = mix(vec3(.048,.15,.28),vec3(1.,.41,.18),smoothstep(.03,.57,p.y));
		sky += vec3(.9,.69,.28)*(1.-smoothstep(.103,.11,length((p-vec2(.69,.398))*vec2(1.38,1.))));
		vec3 sea = mix(vec3(.12,.49,.55),vec3(.017,.076,.145),smoothstep(.54,.95,p.y));
		sea += vec3(.76,.32,.095)*(1.-smoothstep(.01,.19,abs(p.x-.69)))*smoothstep(.0,.6,sin(105.*p.y+field*5.));
		c = mix(sky,sea,step(.557,p.y));
		float rocks = .41+p.x*.38+.034*sin(p.x*19.)+.02*sin(p.x*43.);
		c = mix(c,vec3(.022,.042,.082),smoothstep(rocks,rocks+.01,p.y)*(1.-smoothstep(.34,.46,p.x)));
		lit = c*.52; spall=0.; heat=0.; metal=0.;
	}
	if (UV2.y > .5) {
		heat = 0.;
		spall *= .055;
		paint *= .13;
		streak *= .14;
		lit += c*.19;
	}
	vec3 ox = mix(vec3(.062,.075,.085),vec3(.33,.116,.028),smoothstep(.48,.78,drag));
	c = mix(c,ox,spall*.86);
	c *= (1.-.24*paint)*(1.-streak)*(1.-heat)*(.83+.28*grain);
	c += vec3(.23,.26,.29)*rim*step(.55,flecks)*.42;
	ALBEDO = c;
	ROUGHNESS = clamp(rough+.21*paint-.2*spall+.08*grain,.14,.98);
	METALLIC = mix(metal,.75,spall);
	EMISSION = lit + .21*c*(1.-.8*night);
}
