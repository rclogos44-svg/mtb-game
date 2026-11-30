shader_type spatial;
// Downhill maps, trail treads and anything else meshed with vertex-colour masks.
#include "res://scripts/map_terrain.gdshaderinc"

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	mask = COLOR;
	up = (MODEL_MATRIX * vec4(NORMAL, 0.0)).y;
}

