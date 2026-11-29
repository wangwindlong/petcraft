shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform sampler2D brush : repeat_enable, filter_linear_mipmap;
varying float offset;
void vertex(){
	offset=MODEL_MATRIX[3].x;
	MODELVIEW_MATRIX=VIEW_MATRIX*mat4(vec4(INV_VIEW_MATRIX[0].xyz*length(MODEL_MATRIX[0].xyz),0.),
		vec4(INV_VIEW_MATRIX[1].xyz*length(MODEL_MATRIX[1].xyz),0.),vec4(INV_VIEW_MATRIX[2].xyz,0.),MODEL_MATRIX[3]);
}
void fragment(){
	float wisps=texture(brush,UV*.53+vec2(offset*.21,TIME*-.063)).r;
	float fog=1.-smoothstep(.17,.5,length(UV-.5)+(wisps-.5)*.22);
	ALBEDO=vec3(.79,.93,.96);
	ALPHA=fog*(.26+.39*wisps);
}
