shader_type spatial;
render_mode unshaded, cull_front, shadows_disabled, depth_draw_never;

// Single back shell, in screen pixels. The transition is based on the centre
// so the near and far edges of a spinning skirt do not pulse independently.
varying float shown;
void vertex() {
	float range = length(MODELVIEW_MATRIX[3].xyz);
	shown = smoothstep(2.5,5.7,range);
	vec3 point = VERTEX;
	vec3 n = MODELVIEW_NORMAL_MATRIX * NORMAL;
	vec2 direction = n.xy / max(.16,length(n.xy));
	vec4 view = MODELVIEW_MATRIX * vec4(point,1.);
	// Push only the depth past the full shuttle. A widened cork silhouette
	// must not draw over the brightly lit side of the nose at grazing angles.
	view.xyz *= 1. + .108*length(MODELVIEW_MATRIX[1].xyz)/max(.04,range);
	vec4 clip = PROJECTION_MATRIX * view;
	float radius = max(.85,VIEWPORT_SIZE.y / 900.) * (1.23 + .38*smoothstep(5.,10.,range));
	// Keep a fractional outline as opacity ramps up. Fading both width
	// and opacity from zero lost the edge at intermediate distances.
	clip.xy += 2.*radius*(.35+.65*shown)*direction*clip.w/VIEWPORT_SIZE;
	POSITION = clip;
}
void fragment() {
	if (shown<.001) discard;
	ALBEDO = OUTPUT_IS_SRGB ? vec3(.035,.096,.119) : vec3(.003,.009,.014);
	ALPHA = .90*shown;
}
