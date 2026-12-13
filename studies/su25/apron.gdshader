shader_type spatial;
render_mode specular_disabled;

varying vec2 ground;

void vertex() {
	ground = VERTEX.xz;
}

float grain(vec2 p) {
	vec3 q = fract(p.xyx * vec3(0.1031, 0.103, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

void fragment() {
	vec2 p = ground + vec2(2.5, 1.75);
	vec2 slab = mod(p, 5.0);
	vec2 edge = min(slab, 5.0 - slab);
	float dist = length(ground);
	float aa = max(0.003, length(fwidth(ground)) * 0.45);
	float seams = 1.0 - smoothstep(0.002, 0.013 + aa, min(edge.x, edge.y));
	float base = 0.42 + 0.042 * grain(floor(p / 5.0));
	float grit = grain(floor(ground * 60.0));
	vec3 color = vec3(0.95, 0.98, 1.0) * base;
	color *= 1.0 - 0.45 * seams * (1.0 - smoothstep(0.03, 0.13, aa));
	float parking = min(abs(ground.x), abs(abs(ground.x) - 9.5));
	float line = 1.0 - smoothstep(0.055, 0.064 + aa, parking);
	color = mix(color, vec3(0.88, 0.52, 0.06), line * (0.71 + 0.18 * grit));
	color *= 1.0 + 0.18 * (grit - 0.5) * (1.0 - smoothstep(0.0, 0.045, aa));
	color = mix(color, vec3(0.37, 0.42, 0.32), smoothstep(65.0, 66.0, dist));
	ALBEDO = mix(color, vec3(0.74, 0.78, 0.82), smoothstep(58.0, 310.0, dist));
}
