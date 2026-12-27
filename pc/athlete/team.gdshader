shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// UV.x is a constant panel ID on each original surface. The vertex colours
// were authored in linear light, including skin tone and shading on the face.
uniform int kit;
varying vec3 tint;
varying float shine;

void vertex() {
	float id = UV.x;
	vec3 c = COLOR.rgb;
	vec3 band = vec3(0.97,0.926,0.812);
	vec3 trim = kit == 0 ? vec3(0.06,0.83,0.68) : vec3(1.0,0.64,0.22);
	vec3 shorts = vec3(0.007,0.019,0.055);
	vec3 base = kit == 0 ? vec3(0.001,0.219,0.216) :
		(kit == 1 ? vec3(0.87,0.075,0.021) : vec3(0.72,0.034,0.016));
	shine = 0.17;
	if (id < 1.5 || id == 56.0) {
		if (kit == 2) c *= vec3(0.76,0.654,0.605);
		if (kit == 1) c *= vec3(1.04,1.025,1.02);
		shine = 0.24;
	} else if (id == 46.0 || id == 51.0) {
		if (c.g > 0.56) c = c.r > 0.2 ? trim : band;
		else if (c.b < 0.10) c = shorts;
		else c = base * (0.56 + c.b * 1.20);
	} else if (id == 33.0 || id == 40.0) {
		if (c.g >= 0.10) c = trim * min(1.0,c.g*1.7);
		else c = shorts * max(0.7,c.b*21.0);
	} else if (id == 62.0) {
		if (kit == 0) c *= vec3(0.71,1.12,1.35);
		if (kit == 1) c *= vec3(2.13,1.48,1.14);
		if (kit == 2) c *= vec3(0.72,0.81,0.84);
		shine = 0.23;
	} else if (id == 32.0) {
		if (c.b > 0.4 || c.g > 0.65) c = trim;
		else if (c.b > 0.04) c = band * 0.92;
		else c = shorts;
	} else if (id == 41.0) {
		if (c.r > 0.6 && c.g > 0.6 && c.b > 0.6) c = kit == 2 ? base : band;
		else if (c.b > 0.1 && c.r < 0.04) c = kit == 2 ? band : base;
	} else {
		if (c.b > 0.1 && c.r < 0.12) c = c.g > 0.50 ? trim : base*0.73;
		if (c.g > 0.6 && c.b < 0.15) c = trim;
		if (id == 42.0) {
			shine = 0.42;
			// Panel 42 includes the grip. Keep its dark wrap and the partner's kit.
			if (kit != 0 && COLOR.b > 0.018 && !(COLOR.r > 0.05 && COLOR.g < 0.10)) {
				float far_court = smoothstep(3.0, 6.0, length(MODELVIEW_MATRIX[3].xyz));
				c = mix(c, vec3(1.0, 0.91, 0.012), far_court);
			}
		}
	}
	tint = OUTPUT_IS_SRGB ? mix(c * 12.92, 1.055*pow(c, vec3(1.0/2.4))-0.055, step(0.0031308, c)) : c;
}

void fragment() {
	ALBEDO = tint;
	ROUGHNESS = 0.89 - shine * 0.72;
	SPECULAR = shine;
}
