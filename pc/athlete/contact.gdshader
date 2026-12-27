shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform float alpha = 0.5;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float u = max(0.0, 1.0-dot(p,p));
	ALBEDO = vec3(0.002,0.013,0.023);
	ALPHA = alpha * u * u;
}
