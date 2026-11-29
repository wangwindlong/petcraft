shader_type spatial;
render_mode cull_disabled, unshaded, depth_draw_never;
uniform sampler2D brush : repeat_enable, filter_linear_mipmap;
void fragment(){
	vec2 p=UV;
	float t=TIME;
	float flow=texture(brush,vec2(p.x*1.7,p.y*.43-t*.18)).r;
	float fine=texture(brush,vec2(p.x*4.2+flow*.09,p.y*.6-t*.34)).b;
	float boundary=smoothstep(0.,.10,min(p.x,1.-p.x)+(flow-.5)*.095);
	float strands=smoothstep(.31,.83,flow*.66+fine*.54);
	vec3 aqua=mix(vec3(.20,.56,.65),vec3(.65,.86,.88),p.y*.57+strands*.43);
	ALBEDO=mix(aqua,vec3(.94,.99,1.),strands*.89+smoothstep(.90,1.,p.y)*.10);
	ALPHA=boundary*(.45+.54*strands);
}
