shader_type sky;
uniform sampler2D brush : repeat_enable, filter_linear_mipmap;
void sky(){
	vec3 d=normalize(EYEDIR);
	float up=max(d.y,.0);
	vec3 base=mix(vec3(.60,.79,.92),vec3(.16,.47,.80),smoothstep(-.10,.82,up));
	vec2 uv=d.xz/max(.07,up+.12)*.088;
	float large=texture(brush,uv+vec2(TIME*.0007,0.)).r;
	float edges=texture(brush,uv*2.1+vec2(TIME*.001,0.)).g;
	float density=smoothstep(.48,.73,large*.82+edges*.28)*smoothstep(.00,.12,up);
	vec3 cloud=mix(vec3(.70,.76,.83),vec3(1.,.96,.90),smoothstep(.41,.78,large+.12*edges));
	COLOR=mix(base,cloud,density);
}
