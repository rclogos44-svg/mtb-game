shader_type spatial;
render_mode cull_disabled;
// Timber surfaces made as one solid mesh (wooden berms): boards laid across
// the riding line, every `board` metres round the turn, with dark seams.
uniform vec3 centre;            // turn centre, piece space
uniform float radius = 10.0;
uniform float board = 0.22;
uniform vec3 wood : source_color = vec3(0.60, 0.43, 0.26);
uniform vec3 seam : source_color = vec3(0.22, 0.15, 0.09);
varying vec3 lp;

float hash(float n) { return fract(sin(n * 91.3458) * 47453.5453); }

void vertex() {
	lp = VERTEX;
}

void fragment() {
	vec2 d = lp.xz - centre.xz;
	float s = atan(d.y, d.x) * radius / board;     // board index round the turn
	float id = floor(s);
	float f = fract(s);
	float shade = 0.82 + 0.26 * hash(id);
	// grain runs along each board (up the face), faint
	float grain = 0.96 + 0.04 * sin(length(d) * 61.0 + hash(id) * 40.0) * sin(f * 9.0 + hash(id + 3.0) * 6.0);
	vec3 col = wood * shade * grain;
	col = mix(col, seam, smoothstep(0.9, 0.97, f));
	ALBEDO = col;
	ROUGHNESS = 0.85;
}
