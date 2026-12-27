shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
uniform sampler2D court : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dimple : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D shade : filter_linear_mipmap, repeat_enable;
uniform bool doubles;
uniform float target_side=0.;
uniform float target_width=0.75;
uniform float grain_mean = .11;
uniform float line_coverage = 0.;
varying vec2 at;
void vertex(){
    at=(MODEL_MATRIX*vec4(VERTEX,1.0)).xz;
}
float band(float value, float loc,float halfw,float w) {
    return 1.-smoothstep(halfw-w,halfw+w,abs(value-loc));
}
void fragment(){
    vec2 g = abs(at);
    vec2 dx = dFdx(at), dy = dFdy(at);
    vec2 aa = max((abs(dx)+abs(dy))*.57,vec2(.00015));
    float w=3.05;
    vec2 patch=at/2.04+vec2(0.470,0.82);
    vec3 stone = texture(court,patch).rgb;
    float p = clamp(dot(stone,vec3(.33,.33,.34))/grain_mean,.42,1.51);
    float b = texture(shade,at*.018+vec2(.002,.82)).r;
    float paint = (1.-smoothstep(w-aa.x,w+aa.x,g.x))*(1.-smoothstep(6.70-aa.y,6.70+aa.y,g.y));
    float doubles_lane = smoothstep(2.58-aa.x,2.58+aa.x,g.x);
    // Preserve subpixel far lines on a scaled mobile buffer. Their centres,
    // court boundaries and the 75 cm practice zone remain in world metres.
    vec2 ink = clamp(aa*line_coverage,vec2(.020),vec2(.085));
    float chalk = max(max(band(g.x,3.03,ink.x,aa.x),band(g.x,2.57,ink.x,aa.x)),
                       max(band(g.y,6.68,ink.y,aa.y),band(g.y,5.92,ink.y,aa.y)));
    float service = band(g.y,2.,ink.y,aa.y);
    chalk = max(max(chalk,service),smoothstep(1.96-aa.y,2.+aa.y,g.y)*band(g.x,0.,ink.x,aa.x));
    float concrete = max(smoothstep(5.12-aa.x,5.12+aa.x,g.x),smoothstep(8.22-aa.y,8.22+aa.y,g.y));
    float gutter = max(band(g.x,5.16,.042,aa.x),band(g.y,8.26,.042,aa.y));
    float joints = max(band(fract(at.x/1.24),.5,.003,aa.x),band(fract(at.y/1.24),.5,.003,aa.y));
    vec3 outside = mix(vec3(.216,.347,.264), vec3(.404,.388,.341)*(1.-.42*joints),concrete);
    vec3 middle = mix(vec3(.132,.328,.342),vec3(.145,.336,.345),.52+.46*sin(g.y*.54));
    middle*= 1.-.07*step(1.98,g.y)- (doubles?.0:.19)*doubles_lane;
    vec3 paint_color=mix(outside,middle,paint) * (.837+ .286*b);
    vec3 color=mix(paint_color,vec3(.853,.862,.784),paint*chalk);
    // A painted practice lane, drawn on the far half of the floor. World
    // height stays unchanged, so the line cannot obscure or intercept a shot.
    if(abs(target_side)>.5) {
        float dist=at.x*target_side;
        float inner=2.59-target_width;
        float zone=smoothstep(inner-aa.x,inner+aa.x,dist)*(1.-smoothstep(2.59-aa.x,2.59+aa.x,dist));
        zone*=smoothstep(.04-aa.y,.04+aa.y,-at.y)*(1.-smoothstep(6.70-aa.y,6.70+aa.y,-at.y));
        float edge=band(dist,inner+.026,.027,aa.x);
        float stripe=step(.56,fract((-at.y+.19)/.58));
        float end=band(-at.y,.07,.034,aa.y);
        float alpha=.54+.435*max(end,edge*stripe);
        color=mix(color,vec3(.743,.963,.147),zone*alpha*(1.-.67*chalk));
    }
    color=mix(color,vec3(.066,.082,.073),gutter*(1.-smoothstep(.002,.012,max(g.y-8.3,g.x-5.20))));
    float speckle = mix(.81,1.19,(p-.42)*.917);
    vec2 shadow_uv=at*vec2(.067,.059)+vec2(.057,.392);
    float layer=texture(shade,shadow_uv).r*.72+texture(shade,shadow_uv*3.1).r*.28;
    float branch = 1.-smoothstep(.37,.60,layer);
    float falloff = mix(.15,1.,smoothstep(.05,1.01,length(at*vec2(.26,.131))));
    float leaf = falloff*(.59*branch+.045);
    color*=mix(vec3(1.),vec3(.46,.58,.64),leaf);
    color*=1.-.17*smoothstep(4.3,9.0,length(at));
    ALBEDO = color*speckle;
    // The relief map samples a 2.04 m tile at 1024 texels. Once the
    // smaller pixel footprint exceeds ~2.5 texels at web detail, keep
    // colour grain and skip the second anisotropic read. Gradients must
    // be taken outside the varying branch.
    float weight = line_coverage>0. ? 1.-smoothstep(.0014,.0028,min(aa.x,aa.y)) : 1.;
    vec3 relief = vec3(.5,.5,1.);
    if (weight>0.) relief = textureGrad(dimple,patch,dx/2.04,dy/2.04).rgb;
    NORMAL_MAP = relief;
    NORMAL_MAP_DEPTH=.13*weight;
    ROUGHNESS = .785+(p-.77)*.053;
    SPECULAR = .237;
}
