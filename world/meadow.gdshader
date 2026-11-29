shader_type spatial;
render_mode cull_disabled;
uniform vec4 soil : source_color = vec4(.45,.55,.33,1.);
uniform vec4 clearing : source_color = vec4(.63,.62,.42,1.);
varying vec2 coords;
float random_at(vec2 p) {return fract(sin(dot(p, vec2(127.1,311.7)))*43758.5453);}
float noise_at(vec2 p) {
	vec2 i=floor(p), f=fract(p); f=f*f*(3.-2.*f);
	return mix(mix(random_at(i),random_at(i+vec2(1.,0.)),f.x),mix(random_at(i+vec2(0.,1.)),random_at(i+vec2(1.)),f.x),f.y);
}
void vertex() {coords=(MODEL_MATRIX*vec4(VERTEX,1.)).xz;}
void fragment(){
	float n=noise_at(coords*.72)+noise_at(coords*2.2)*.28;
	float edge=length(coords*vec2(.23,.175)) + n*.45;
	float patch=1.-smoothstep(.85,1.38,edge);
	ALBEDO=mix(soil.rgb,clearing.rgb,patch)*(.88+n*.17);
	ROUGHNESS=.95;
}
