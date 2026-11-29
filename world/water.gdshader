// Adapted from Simple River by Vuicik1989 (CC0), Godot Shaders.
// Source and local changes are documented in licenses/SimpleRiver.md.
shader_type spatial;
render_mode cull_disabled, depth_draw_never;
uniform sampler2D brush : repeat_enable, filter_linear_mipmap;
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform vec4 shallow : source_color = vec4(.20,.80,.74,1.);
uniform vec4 deep : source_color = vec4(.08,.37,.54,1.);
uniform vec4 foam_color : source_color = vec4(.81,.97,.92,1.);
uniform vec2 plunge = vec2(11.0,-26.3);
uniform float flow_speed = .8;
varying vec3 world_pos;

void vertex(){
	world_pos=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	vec2 wave_uv=world_pos.xz*.052+vec2(TIME*.012,TIME*.006);
	float noise1=textureLod(brush,wave_uv,0.).r;
	float noise2=textureLod(brush,wave_uv*.5+vec2(TIME*.003,0.),0.).g;
	VERTEX.y+=((noise1+noise2)*.5-.5)*.085;
}
void fragment(){
	vec2 p=world_pos.xz;
	vec2 uv=p*vec2(.054,.083);
	float t=TIME*flow_speed;
	float channelA=texture(brush,uv-vec2(.008*t,.016*t)).r;
	float channelB=texture(brush,uv*.5+vec2(sin(uv.y)*.17,.009*t)).g;
	vec2 ripple=vec2(channelA-.5,channelB-.5);
	vec2 distortion=vec2(sin(t+(p.x+p.y)*1.8),cos(t+(p.x-p.y)*1.2))*.0008+ripple*.008;
	float d=textureLod(depth_texture,SCREEN_UV,0.).r;
	vec4 background=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,mix(CLIP_SPACE_FAR,1.,d),1.);
	float thickness=max(0.,VERTEX.z-background.z/background.w);
	float absorption=1.-exp(-thickness*.53);
	vec3 refraction=textureLod(screen_texture,clamp(SCREEN_UV+distortion*absorption,vec2(.001),vec2(.999)),0.).rgb;
	float caustic=1.-smoothstep(.014,.084,abs(channelA-channelB+.10*sin(p.y*2.+t)));
	vec3 tint=mix(shallow.rgb,deep.rgb,absorption);
	vec3 bed=refraction*vec3(.51,.92,.85)+shallow.rgb*caustic*.55;
	vec3 water=mix(bed,tint,.30+absorption*.61);
	float rim=pow(1.-clamp(dot(normalize(VIEW),NORMAL),0.,1.),3.);
	water=mix(water,vec3(.36,.63,.76),rim*.39);
	float edge=1.-smoothstep(.12,.93,thickness);
	float mask=(channelA+channelB)*.95;
	float lace=smoothstep(.5,.8,edge+(.80-mask)*1.4);
	float wavelet=smoothstep(.52,.62,channelA)*caustic*.36;
	float wake=(1.-smoothstep(.6,3.8,length((p-plunge)*vec2(.8,1.))))*smoothstep(.3,.83,mask);
	ALBEDO=mix(water,foam_color.rgb,clamp(lace+wavelet+wake,0.,.94));
	NORMAL=normalize((VIEW_MATRIX*vec4(normalize(vec3(ripple.x*.25,1.,ripple.y*.28)),0.)).xyz);
	ROUGHNESS=.23;
	SPECULAR=.55;
	ALPHA=.98;
}
