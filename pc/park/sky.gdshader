shader_type sky;
uniform sampler2D woodland : source_color, filter_linear_mipmap, repeat_enable;
uniform float focus = .802;
uniform float web_detail = 0.;
uniform float strength = 1.0;
void sky() {
    vec3 d = EYEDIR;
    float u = atan(d.x, -d.z) / TAU + focus;
    float elevation = asin(clamp(d.y,-1.,1.));
    float t = mix(.82, 1., smoothstep(.0, 1.51, abs(elevation)));
    float v = .509 - elevation * t / PI;
    // Keep small canopy highlights softer than a white shuttle on a high clear.
    float crown = smoothstep(.045,.53,d.y);
    // The web panorama is already reduced to 2048x1024 at import.
    // Keep its native foliage detail instead of blending a blurrier mip.
    vec3 sky = textureLod(woodland,vec2(u,v),mix(.65+1.06*crown,0.,web_detail)).rgb;
    vec3 mild = vec3(.258,.364,.377);
    // Keep the canopy a little behind the live action in contrast.
    float height = smoothstep(-.06, .78, d.y);
    sky *= mix(vec3(.82,.9,.92),vec3(.87,.94,1.02),height);
    sky=mix(sky,mild,.088*(1.-height));
    vec3 rim = normalize(vec3(-1.,.53,-.27));
    float halo = max(0.,dot(d,rim));
    float h2=halo*halo;
    float h4=h2*h2;
    float h6=h4*h2;
    float h8=h4*h4;
    float h16=h8*h8;
    sky += vec3(1.,.785,.53) * h6 * (.09 + .28*h16*h16);
    sky *= 1.-.19*crown;
    sky = mix(sky,vec3(.178,.237,.25),.095*crown);
    COLOR = sky*strength;
}
