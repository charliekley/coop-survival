shader_type canvas_item;
render_mode unshaded;
uniform float approach = 0.0;
uniform float seconds = 0.0;

float hash(vec2 v) {
	return fract(sin(dot(v, vec2(42.71, 13.93))) * 1345.93);
}
float edge(float d) { return 1.0 - smoothstep(-0.6, 0.6, d); }
float box(vec2 p, vec2 b) { return max(abs(p.x)-b.x,abs(p.y)-b.y); }

void fragment() {
	vec2 p = (UV - 0.5) * vec2(520., 310.);
	vec3 bg = vec3(.024,.053,.084);
	vec3 ice = vec3(.39,.91,.90);
	vec3 ember = vec3(1.,.42,.17);
	vec2 cell = floor(p / 23.);
	float h = hash(cell);
	vec2 dotpos = (fract(p/23.) - .16 - .68*vec2(h,hash(cell.yx+3.))) * 23.;
	float star = edge(length(dotpos)-.85*h)*(.38+.2*sin(1.5*seconds+37.*h));
	vec3 col = bg + ice * star;
	vec2 center = vec2(84.,60.);
	float r = length(p-center)-73.;
	col += ice * .14*exp(-.08*abs(r));
	col = mix(col,vec3(.045,.135,.18)+ice*.23*exp(-.095*abs(r)),edge(r));
	col += ice*(edge(abs(r)-.7)*.85+edge(abs(r-6.)-.18)*.34);
	vec2 u = (p-center)/73.;
	float bands = sin(20.*u.y+4.*u.x+2.*sin(4.*u.x+3.*u.y)+.3*seconds);
	col += ice*.05*smoothstep(.1,.8,bands)*edge(r+3.);
	col *= 1.-.52*edge(length(p-center-vec2(26.,18.))-76.)*edge(r);
	vec2 impact = center + vec2(-43.,-59.);
	float t = smoothstep(0.,1.,approach);
	vec2 ship = mix(vec2(-141.,-86.),impact,t);
	ship.y -= 17.*sin(t*3.14159);
	vec2 q = p-ship;
	float a = .19+.57*t+.08*sin(seconds*5.);
	q = mat2(vec2(cos(a),-sin(a)),vec2(sin(a),cos(a))) * q;
	float tail = clamp(1.+q.x/84.,0.,1.);
	float flare = abs(q.y+sin(.29*q.x+seconds*17.)*(1.-tail)*2.);
	float plume = edge(flare-(3.+sin(q.x+seconds*16.))*tail)*step(q.x,-6.)*tail;
	col += ember*(plume+exp(-.19*flare)*tail*.47*step(q.x,-6.));
	float pod = min(box(q,vec2(8.,5.)),length(q-vec2(6.,0.))-5.);
	pod = min(pod,box(vec2(q.x+6.+.45*abs(q.y),q.y),vec2(2.,9.)));
	col = mix(col,vec3(.94,.95,.90),edge(pod));
	col = mix(col,ember,edge(box(q+vec2(5.,0.),vec2(1.6,5.))));
	col = mix(col,bg,edge(length(q-vec2(5.,0.))-2.5));
	float wave = length(p-impact);
	col += ember * smoothstep(.86,1.,approach) * (exp(-wave*.07)+.75*edge(abs(wave-17.)-.6));
	col = mix(bg,col,1.-smoothstep(.78,1.,max(abs(UV.x-.5),abs(UV.y-.5))*2.));
	COLOR = vec4(col,1.);
}
