shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// In flight the shaft and grain are smaller than a pixel. Keep the original
// mesh, winding, normals and sunlight. Compensate only the white vanes for
// light scattered through their backs, without a second surface or pass.
varying float latitude;
varying float scatter;
void vertex() {
	latitude = VERTEX.y;
	scatter = smoothstep(2.05, 4.3, length(MODELVIEW_MATRIX[3].xyz));
}
void fragment() {
	if (!FRONT_FACING) NORMAL = -NORMAL;
	vec3 base = COLOR.rgb;
	float vane = smoothstep(.013, .038, -latitude);
	float nose = step(-.006, latitude);
	base *= 1. - .074 * nose - .035 * vane;
	vec3 albedo = OUTPUT_IS_SRGB ? base :
		mix(base / 12.92, pow((base + .055) / 1.055, vec3(2.4)), step(vec3(.04045), base));
	ALBEDO = albedo;
	float transmitted = mix(.38, .08, smoothstep(.022, .082, abs(latitude)));
	EMISSION = albedo * (transmitted + scatter * (.13 * nose + .34 * vane));
	ROUGHNESS = .78;
	SPECULAR = .15;
}
