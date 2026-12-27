shader_type spatial;
render_mode cull_disabled,unshaded,shadows_disabled,depth_prepass_alpha;
varying vec2 pos;
void vertex(){
	pos=VERTEX.xy;
	float span=VERTEX.x/3.05;
	VERTEX.y -= .026*(1.-span*span);
}
void fragment(){
	vec2 p = pos/vec2(.019,.0195);
	vec2 w=max(fwidth(p),vec2(.001));
	vec2 l=abs(fract(p-.5)-.5);
	vec2 weight=(1.-smoothstep(vec2(.06)-w*.64,vec2(.06)+w*.64,l));
	weight*=.12/max(vec2(.12), w*.89);
	vec2 b=mix(weight,vec2(.105),smoothstep(.33,1.,w));
	float knotted = max(b.x,b.y)+.37*min(b.x,b.y);
	float border = abs(pos.y);
	float bottom = step(pos.y,-.364);
	float top=step(.344,pos.y);
	float rim=step(3.031,abs(pos.x));
	float seam=max(max(top,rim),bottom);
	vec3 edge=mix(vec3(.76,.769,.73), vec3(1.,.959,.835),.72*smoothstep(.344,.38,pos.y));
	edge*=1.-.17*(1.-smoothstep(.001,.002,abs(pos.y-.350)));
	ALBEDO=mix(vec3(.004,.016,.017),edge,seam);
	ALPHA =mix(.013+ .78*clamp(knotted,0.,1.),.995,seam);
}
