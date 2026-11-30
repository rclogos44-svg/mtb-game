shader_type spatial;
// Downhill maps, the hillside: a flat grid chunk lifted by the carved heightfield
// (the same data the collision uses), colour masks from a matching texture.
#include "res://scripts/map_terrain.gdshaderinc"

uniform sampler2D height_tex : filter_nearest;   // R32F, heights / step
uniform sampler2D mask_tex : filter_nearest;     // RGBA8 masks per grid point
uniform float step = 2.5;
uniform ivec2 grid_size;
uniform ivec2 chunk_cell;                         // this chunk's first grid point

float hgt(ivec2 g) {
	g = clamp(g, ivec2(0), grid_size - ivec2(1));
	return texelFetch(height_tex, g, 0).r * step;
}

void vertex() {
	ivec2 g = chunk_cell + ivec2(round(VERTEX.xz / step));
	VERTEX.y = hgt(g);
	float hx = hgt(g + ivec2(1, 0)) - hgt(g - ivec2(1, 0));
	float hz = hgt(g + ivec2(0, 1)) - hgt(g - ivec2(0, 1));
	NORMAL = normalize(vec3(-hx, 2.0 * step, -hz));
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	mask = texelFetch(mask_tex, clamp(g, ivec2(0), grid_size - ivec2(1)), 0);
	up = (MODEL_MATRIX * vec4(NORMAL, 0.0)).y;
}
