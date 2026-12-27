shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// The vertex colours are stored in sRGB. Their alpha on the hand is an
// independent flex mask, fully rigid for all digits and the thumb pad.
uniform int finish = 0;
uniform vec4 joint_q = vec4(0.,0.,0.,1.);
uniform float bend = 0.0;
uniform float span = 1.0;
varying vec3 p;

vec3 rotate_quat(vec3 v, vec4 q) {
	return v + 2.0 * cross(q.xyz, cross(q.xyz, v) + v * q.w);
}
vec3 sample_linear(vec3 col) {
	return mix(col / 12.92, pow((col + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045),col));
}
void vertex(){
	if (finish == 1 || finish == 7) {
		vec3 joint = finish == 1 ? vec3(.038,-.046,.052) : vec3(0.);
		vec4 q = normalize(mix(vec4(0.,0.,0.,1.),joint_q,COLOR.a));
		VERTEX = joint + rotate_quat(VERTEX - joint, q);
		NORMAL = normalize(rotate_quat(NORMAL, q));
	}
	if (finish == 4) {
		// The two ends of the shaft are clamped into the ferrule and T.
		float t = clamp((VERTEX.y + .363) / .216, 0., 1.);
		float s = sin(t*PI);
		VERTEX.z += bend*s*s;
		NORMAL.y -= NORMAL.z*bend*PI/.216*sin(2.*PI*t);
		NORMAL = normalize(NORMAL);
	}
	if (finish == 2 && VERTEX.y > .094) {
		VERTEX.y = .094 + span*(VERTEX.y-.094);
		NORMAL.y /= span;
		NORMAL = normalize(NORMAL);
	}
	p = VERTEX;
}
void fragment(){
	vec3 n = normalize(NORMAL);
	if (!FRONT_FACING) n = -n;
	NORMAL = n;
	vec3 base = COLOR.rgb;
	float rim = pow(1. - clamp(dot(normalize(VIEW),n),0.,1.), 2.);
	float fuzz = .0;
	float sheen = .12;
	float rough = .37;
	float glow = .055;
	float spec = .3;
	if (finish == 1 || finish == 2 || finish == 7) {
		// Warm reflected light under the fingers.
		base *= vec3(.916,.875,.896);
		fuzz = .022;
		sheen = .0;
		rough = .67;
		glow = .081;
		spec = .156;
	}
	if (finish == 3 || finish == 5) {
		rough = .8;
		spec = .13;
		fuzz = .018;
		sheen = .0;
		if (finish == 3) {
			float rib = p.y*2430.;
			base *= 1. - .052*(1.-smoothstep(.8,2.7,fwidth(rib)))*cos(rib);
		}
		if (finish == 5) {
			vec2 chart = vec2(atan(p.x,p.z)*.014,p.y);
			vec2 grain = chart*2250.;
			float mask = smoothstep(-.519,-.510,p.y)*(1.-smoothstep(-.388,-.382,p.y));
			float dots = sin(grain.y + grain.x) * cos(grain.x - grain.y);
			base *= 1.-mask*.055*(1.-smoothstep(1.,3.,length(fwidth(grain))))*dots;
			base *= 1.-.23*(1.-smoothstep(.032,.066,abs(p.y+.45)));
		}
	}
	if (finish == 6) {
		// Feathers scatter light on both sides. Keep the cork legible in shade.
		rough = .78;
		fuzz = .026;
		glow = mix(.38,.08,smoothstep(.022,.082,abs(p.y)));
		sheen = .0;
		spec = .15;
		if (p.y > -.006) {
			vec3 grain = p*2300.;
			float texture_amt = 1.-smoothstep(.9,3.,length(fwidth(grain)));
			float leather = sin(grain.z + grain.x) * sin(1.76*grain.y - 2.1*grain.z);
			base *= .926 - .036*texture_amt*leather;
			base *= mix(vec3(1.),vec3(.95,.92,.87),smoothstep(.009,.012,p.y));
		}
		if (p.y < -.034) {
			float angle = atan(p.x,p.z)/TAU * 16.;
			float span_x = fract(angle + .291) - .5;
			float u = abs(span_x);
			float phase = 4200.*p.y + u*9.;
			float detail = 1.-smoothstep(.95,3.,fwidth(phase));
			float shade = .018*cos(phase)*detail + .055*smoothstep(.275,.492,u);
			base *= .98-shade;
		}
	}
	base = min(vec3(1.),base);
	vec3 albedo = OUTPUT_IS_SRGB ? base : sample_linear(base);
	ALBEDO = albedo;
	EMISSION = albedo * (glow+rim*fuzz) + sheen*rim*vec3(.11,.22,.31);
	ROUGHNESS = rough;
	SPECULAR = spec;
	METALLIC = sheen;
}
