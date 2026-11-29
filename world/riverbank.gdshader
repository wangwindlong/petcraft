shader_type spatial;
uniform sampler2D brush : repeat_enable, filter_linear_mipmap;
varying vec2 coords;
void vertex(){ coords=(MODEL_MATRIX*vec4(VERTEX,1.)).xz; }
void fragment(){
	vec3 pigment=texture(brush,coords*.092).rgb;
	float grain=texture(brush,coords*.68).b;
	ALBEDO=COLOR.rgb*(.83+pigment.r*.20+grain*.09)+vec3(.009,.012,.002)*smoothstep(.43,.83,pigment.g);
	ROUGHNESS=.96;
}
