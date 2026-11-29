shader_type spatial;
render_mode cull_disabled;
uniform sampler2D leaf : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 tint : source_color = vec4(.48,.62,.34,1.);
varying float sway;
void vertex() {
	sway = sin(TIME*1.25 + MODEL_MATRIX[3].x*.29 + MODEL_MATRIX[3].z*.12);
	VERTEX.x += .021*sway*(1.-UV.y);
}
void fragment() {
	vec4 sample_leaf = texture(leaf, UV);
	ALBEDO = tint.rgb*(.69+sample_leaf.g*.91);
	ALPHA = sample_leaf.a;
	ALPHA_SCISSOR_THRESHOLD = .53;
	ROUGHNESS = 1.;
	SPECULAR = .06;
}
