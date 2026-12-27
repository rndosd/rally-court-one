shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;

uniform float dip = 0.0;
uniform vec2 offset = vec2(0.);
varying vec2 xy;
void vertex() {
	xy = VERTEX.xy;
	vec2 r = xy / vec2(0.1035*(1.+.044*xy.y/.130),.130);
	vec2 d = (xy-offset)/vec2(.093,.115);
	float inside = smoothstep(0.,.4,1.-length(r));
	VERTEX.z += dip * exp(-4.*dot(d,d)) * inside;
}
void fragment(){
	vec2 uv = xy / vec2(.1035*(1.+.044*xy.y/.130),.130);
	vec2 q = xy / vec2(.00865,.0098) + vec2(0.,.5);
	vec2 px = max(vec2(.0001),.82*fwidth(q));
	vec2 dist = abs(fract(q)-.5);
	// Analytic coverage, tending to the average for distant or grazing views.
	vec2 h = vec2(.050,.045);
	vec2 coverage = clamp((h-dist)/px+.5,vec2(0.),min(2.*h/px,vec2(1.)));
	coverage = mix(coverage,2.*h,smoothstep(vec2(.45),vec2(.94),px));
	float weave = 1. - (1.-coverage.x)*(1.-coverage.y);
	if (dot(uv,uv)>1.) discard;
	vec2 st = xy*1000.;
	// A small open feather mark applied directly on the strings.
	float stripe = st.y - 0.78*abs(st.x+st.y*.24);
	float mark = step(abs(stripe+17.),3.2) + step(abs(stripe+5.),3.2);
	float edge = 1.-smoothstep(23.,27.,abs(st.x+st.y*.24));
	vec3 tint = mix(vec3(.943,.995,.966),vec3(.043,.41,.464),edge*mark*.82);
	ALBEDO = OUTPUT_IS_SRGB ? tint : pow(tint,vec3(2.2));
	ALPHA = weave*.93;
}
