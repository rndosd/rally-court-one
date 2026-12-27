shader_type spatial;
render_mode cull_disabled,unshaded,shadows_disabled;
varying vec2 mesh_pos;
void vertex(){mesh_pos=VERTEX.xy;}
void fragment(){
	vec2 g=vec2(mesh_pos.x+mesh_pos.y,mesh_pos.x-mesh_pos.y)/.11;
	vec2 w=max(fwidth(g),vec2(.002));
	vec2 line=abs(fract(g)-.5);
	vec2 m=1.-smoothstep(vec2(.022)-w*.52,vec2(.022)+w*.52,line);
	m*=vec2(.044)/max(vec2(.044), w*.72);
	m=mix(m,vec2(.031),smoothstep(.24,.81,w));
	ALBEDO=vec3(.003,.024,.025);
	ALPHA=.048+.69*max(m.x,m.y);
}
