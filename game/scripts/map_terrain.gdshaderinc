// Shared by map_terrain.gdshader (trail treads, from vertex colours) and
// map_terrain_gpu.gdshader (the hillside, displaced from the heightfield).
// Masks: R = ridden tread  G = rock  B = snow  A = forest floor

uniform vec3 grass_a : source_color = vec3(0.27, 0.33, 0.15);
uniform vec3 grass_b : source_color = vec3(0.36, 0.39, 0.19);
uniform vec3 meadow : source_color = vec3(0.46, 0.43, 0.25);
uniform vec3 forest : source_color = vec3(0.34, 0.28, 0.19);
uniform vec3 rock_a : source_color = vec3(0.50, 0.48, 0.44);
uniform vec3 rock_b : source_color = vec3(0.37, 0.35, 0.32);
uniform vec3 snow : source_color = vec3(0.92, 0.94, 0.97);
uniform vec3 dirt_a : source_color = vec3(0.47, 0.35, 0.23);
uniform vec3 dirt_b : source_color = vec3(0.38, 0.28, 0.19);

varying vec3 wpos;
varying vec4 mask;
varying float up;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

void fragment() {
	vec2 p = wpos.xz;
	float n1 = noise(p * 0.08), n2 = noise(p * 0.7), n3 = noise(p * 5.0);
	float n = n1 * 0.45 + n2 * 0.35 + n3 * 0.2;
	// hillside: alpine grass with paler meadow patches, needle litter under the trees
	vec3 g = mix(grass_a, grass_b, n);
	g = mix(g, meadow, smoothstep(0.55, 0.75, n1 * 0.7 + n2 * 0.3) * 0.6);
	g = mix(g, forest * (0.85 + 0.3 * n2), clamp(mask.a, 0.0, 1.0));
	// rock wherever the builder says so, and on anything steep
	float r = clamp(mask.g + smoothstep(0.72, 0.55, up), 0.0, 1.0);
	r = smoothstep(0.35, 0.65, r + (n2 - 0.5) * 0.4);
	vec3 rk = mix(rock_b, rock_a, n2 * 0.7 + n3 * 0.3);
	rk *= 0.88 + 0.2 * noise(vec2(wpos.y * 3.0, p.x * 0.3));        // strata
	vec3 col = mix(g, rk, r);
	col = mix(col, snow * (0.95 + 0.05 * n3), smoothstep(0.4, 0.7, mask.b + (n2 - 0.5) * 0.3) * smoothstep(0.55, 0.8, up));
	// tread: packed dirt with tyre streaks; rocky in the rock gardens
	vec3 t = mix(dirt_b, dirt_a, n);
	t *= 0.93 + 0.07 * noise(vec2(p.x * 7.0, p.y * 7.0));
	t = mix(t, mix(rock_b, rock_a, n3) * 0.95, smoothstep(0.3, 0.7, mask.g) * mask.r);
	float tr = smoothstep(0.15, 0.6, mask.r);
	ALBEDO = mix(col, t, tr);
	ROUGHNESS = mix(0.95, 0.9, tr);
}
