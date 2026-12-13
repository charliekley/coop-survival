shader_type spatial;
uniform sampler2D wear : filter_linear_mipmap, repeat_enable;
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
	float heat = (1.-smoothstep(.03,.65,chassis.y+field*.28))*.82;
	float streak = smoothstep(.52,.84,drag)*(.1+.4*paint);
	float kind = floor(UV2.x+.5);
	vec3 lit = vec3(0.);
	float metal = .28;
	float rough = .66;
	if (kind == 1.) {
		// Retroreflective caution tape on the service hatches.
		c = mix(vec3(.017,.022,.026),vec3(.96,.39,.034),step(.52,fract(p.x*8.+p.y*.53)));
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
		lit=c*live*(.75+.6*scan);
		c *= .24;
		spall *= .2;
	} else if(kind == 4.) {
		// Printed service identifier: bracketed data bars and a single long index mark.
		float bars = step(.51,fract(p.x*17.)) * step(.12,p.y) * step(p.y,.67);
		c = mix(c,vec3(.012,.029,.041),max(bars,step(.8,p.y)));
	}
	vec3 ox = mix(vec3(.062,.075,.085),vec3(.33,.116,.028),smoothstep(.48,.78,drag));
	c = mix(c,ox,spall*.86);
	c *= (1.-.48*paint)*(1.-streak)*(1.-heat)*(.83+.28*grain);
	c += vec3(.23,.26,.29)*rim*step(.55,flecks)*.42;
	ALBEDO = c;
	ROUGHNESS = clamp(rough+.21*paint-.2*spall+.08*grain,.14,.98);
	METALLIC = mix(metal,.75,spall);
	EMISSION = lit + .21*c;
}
