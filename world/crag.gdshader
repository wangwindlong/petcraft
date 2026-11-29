shader_type spatial;
uniform sampler2D brush : repeat_enable, filter_linear_mipmap;
varying vec3 pos;
varying vec3 slope;
varying vec4 tint;
void vertex(){
	pos=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	slope=normalize(MODEL_NORMAL_MATRIX*NORMAL);
	tint=INSTANCE_CUSTOM;
}
void fragment(){
	vec3 w=pow(abs(normalize(slope)),vec3(4.));
	w/=max(.001,w.x+w.y+w.z);
	vec3 n=texture(brush,pos.yz*.081).rgb*w.x+texture(brush,pos.xz*.081).rgb*w.y+texture(brush,pos.xy*.081).rgb*w.z;
	float fracture=abs(fract(pos.y*.31+pos.x*.12+pos.z*.066+n.r*.78)-.5);
	float joint=(1.-smoothstep(.008,.037,fracture))*smoothstep(.32,.67,n.b);
	float hue=clamp(n.r*.64+n.b*.22+tint.r*.19,0.,1.);
	vec3 stone=mix(vec3(.39,.32,.34),vec3(.80,.64,.49),hue);
	stone*=1.-.105*joint;
	stone=mix(stone,vec3(.34,.34,.37),.30*(1.-smoothstep(-.9,.1,pos.y)));
	float lichen=smoothstep(.70,.89,slope.y+(n.r-.51)*.42+(n.g-.49)*.30);
	vec3 turf=mix(vec3(.29,.31,.14),vec3(.52,.56,.23),n.g);
	ALBEDO=mix(stone,turf,lichen*.83);
	ROUGHNESS=.92;
}
