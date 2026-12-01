shader_type spatial;
render_mode cull_disabled;
// Builder dirt pieces: the same packed-dirt look as the trails' tread.
#include "res://scripts/map_terrain.gdshaderinc"

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	mask = vec4(1.0, 0.0, 0.0, 0.0);
	up = (MODEL_MATRIX * vec4(NORMAL, 0.0)).y;
}
