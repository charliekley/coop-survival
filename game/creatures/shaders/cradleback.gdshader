shader_type spatial;
// The horizon giant: one unshadowed mesh that walks in the vertex shader and shades itself.
// COLOR (cradleback.py): r = leg (1..6)/8, g = hip 0 .. foot 1, b = glow seam, a = sway.
// It does its own haze: engine fog would erase it at this range, and it must stay a silhouette.
render_mode unshaded, fog_disabled, shadows_disabled, blend_mix, depth_draw_always, cull_disabled;

uniform float walk = 0.;       // cycles walked
uniform float stride = 84.;
uniform float presence = 1.;
uniform float haze_share = .6;
uniform float light_up = 1.;   // 1 by day, small at night
uniform float glow = 0.;
// All colours here are linear: renderers disagree on what source_color means for unshaded output.
uniform vec3 haze = vec3(.3);
uniform vec3 body = vec3(.0137,.0196,.043);
uniform vec3 sun_dir = vec3(0.,1.,0.);
uniform vec3 sun_tint = vec3(1.);

const float STANCE = .76;
const float KNEE = .4;
const float LIFT = 27.;
// Order in which the feet land, front right first. Never more than two in the air.
const float OFFSET[6] = {0.,.5,.6667,.1667,.3333,.8333};
const vec3 SEAM = vec3(.22,.95,.8);

varying float seam;
varying float height;

vec3 foot_at(float phase){
	float half_step = stride*STANCE*.5;
	if(phase<STANCE){
		// On the ground: slides back under the body exactly as fast as the body moves on.
		return vec3(0.,0.,mix(-half_step,half_step,phase/STANCE));
	}
	float s = (phase-STANCE)/(1.-STANCE);
	return vec3(0.,sin(s*PI)*LIFT,mix(half_step,-half_step,smoothstep(0.,1.,s)));
}

void vertex(){
	float beat = walk*TAU;
	// The vault rises and rolls a little with each pair of steps.
	float free_part = 1.-COLOR.g*step(.05,COLOR.r);
	vec3 carry = vec3(sin(beat)*1.6,sin(beat*3.+.6)*1.5,0.);
	int leg = int(round(COLOR.r*8.))-1;
	if(leg>=0){
		vec3 foot = foot_at(fract(walk+OFFSET[leg]));
		vec3 knee = vec3(0.,foot.y*.55+abs(foot.z)*-.06,foot.z*.42);
		VERTEX += COLOR.g<KNEE ? knee*(COLOR.g/KNEE) : mix(knee,foot,(COLOR.g-KNEE)/(1.-KNEE));
	}
	float bend = COLOR.a*COLOR.a;
	VERTEX.x += sin(beat*2.+VERTEX.z*.013)*13.*bend;
	VERTEX.y += sin(beat*3.+VERTEX.z*.021)*5.*bend;
	VERTEX += carry*free_part;
	seam = COLOR.b;
	height = VERTEX.y;
}

vec3 encode(vec3 c){
	c = max(c,vec3(0.));
	return mix(1.055*pow(c,vec3(1./2.4))-.055,c*12.92,lessThan(c,vec3(.0031308)));
}

void fragment(){
	vec3 n = normalize((INV_VIEW_MATRIX*vec4(NORMAL,0.)).xyz);
	vec3 view = normalize((INV_VIEW_MATRIX*vec4(VIEW,0.)).xyz);
	float sky = n.y*.5+.5;
	float lit = max(dot(n,sun_dir),0.);
	// Light from behind catches the edges.
	float rim = pow(1.-abs(dot(NORMAL,VIEW)),3.)*pow(max(dot(-view,sun_dir),0.),2.);
	vec3 col = body*(.45+.75*sky)*light_up+sun_tint*(lit*.09+rim*.16)*light_up;
	float mist = 1.-smoothstep(-15.,95.,height);
	col = mix(col,haze,clamp(haze_share+mist*.38,0.,1.));
	col += SEAM*seam*glow;
	// The Compatibility renderer takes unshaded colour as already encoded.
	ALBEDO = OUTPUT_IS_SRGB ? encode(col) : col;
	ALPHA = presence*smoothstep(-6.,34.,height);
}
