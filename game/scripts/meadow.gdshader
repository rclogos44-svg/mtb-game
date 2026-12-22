shader_type spatial;
render_mode cull_disabled;
void vertex() {
	float phase = dot(MODEL_MATRIX[3].xz,vec2(0.32,0.19));
	VERTEX.x += max(VERTEX.y,0.0)*0.14*sin(phase+TIME*2.3);
}
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.95;
}
