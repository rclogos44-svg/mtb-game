shader_type spatial;
uniform sampler2D soil : repeat_enable, filter_linear_mipmap_anisotropic;
void fragment() {
	float fine = texture(soil, UV * 0.71).r;
	float patches = texture(soil, UV * 0.043).r;
	float dirt = texture(soil, UV * vec2(0.33,0.057)).r;
	float x = abs(UV.x);
	float grass = smoothstep(3.95,5.8, x + (patches-0.5)*1.65);
	vec3 clay = mix(vec3(0.22,0.085,0.039),vec3(0.49,0.255,0.11),dirt);
	float rut = smoothstep(0.02,0.13,abs(x-0.55+0.12*sin(UV.y*0.37)));
	clay *= 0.86 + 0.14*rut + 0.13*(1.0-smoothstep(1.7,3.6,x));
	float chalk = 1.0-smoothstep(0.035,0.065+fwidth(x),abs(x-3.38+0.04*fine));
	clay = mix(clay,vec3(0.87,0.69,0.44),chalk*(0.36+fine*0.54));
	vec3 meadow = mix(vec3(0.053,0.075,0.025),vec3(0.23,0.25,0.076),patches);
	ALBEDO = mix(clay,meadow,grass)*(0.61+0.45*fine+0.32*patches);
	ROUGHNESS = 0.93;
}
