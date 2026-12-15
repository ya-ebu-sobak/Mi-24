shader_type spatial;

uniform sampler2D grain : repeat_enable, filter_linear_mipmap;

float line(float d, float width, float pixel) {
	return clamp((width - abs(d)) / pixel + 0.5, 0.0, min(1.0, 2.0 * width / pixel));
}

// Тень на бетоне направлена туда же, куда и тени на лугу.
float shadow(vec2 offset, vec2 size, float height) {
	vec2 sun = vec2(0.5, -0.8660254);
	vec2 across = vec2(0.8660254, 0.5);
	vec2 v = sun * height * 1.3;
	vec2 point = offset - v;
	vec2 edge = abs(point) - size - abs(v);
	float diagonal = abs(dot(point, across)) - dot(size, across);
	float side = max(max(edge.x, edge.y), diagonal);
	float distance_wall = length(max(abs(offset) - size, vec2(0.0)));
	float penumbra = 0.11 + 0.027 * distance_wall;
	return 0.32 * (1.0 - smoothstep(-penumbra, penumbra, side)) + 0.26 * (1.0 - smoothstep(0.0, 0.95, distance_wall));
}

void fragment() {
	vec2 p = UV;
	vec2 px = max(fwidth(p), vec2(0.002));
	vec2 q = p - vec2(-37.0, 9.0);
	float edge = max(abs(q.x - 14.0), abs(q.y - 14.0));
	vec3 slow = texture(grain, p * 0.009).rgb - 0.5;
	float sand = texture(grain, p * 0.57).b - 0.5;
	vec2 joints = 4.0 * abs(fract(q / 4.0 + 0.5) - 0.5);
	float seam = max(line(joints.x, 0.018, px.x), line(joints.y, 0.018, px.y));
	float slab = textureLod(grain, (floor(q / 4.0) + 0.5) / 128.0, 0.0).r - 0.5;
	vec3 tint = vec3(0.484, 0.47, 0.425) + 0.083 * slab + 0.117 * slow.r + 0.181 * sand;
	vec2 front = p - vec2(-28.0, 18.0);
	float track = line(abs(front.x) - 1.74, 0.32, px.x) * smoothstep(-8.6, -0.6, front.y);
	tint -= (0.092 + slow.g * 0.067) * track;
	// Место стоянки и короткие метки со стороны ворот.
	float margin = line(edge - 13.42, 0.052, max(px.x, px.y));
	float dash = line(mod(q.y, 1.2) - 0.6, 0.33, px.y);
	float stripes = line(abs(front.x) - 5.0, 0.082, px.x) * dash * line(front.y + 4.6, 3.8, px.y);
	float stop = line(front.x, 4.97, px.x) * line(front.y + 0.65, 0.096, px.y);
	float wear = clamp(0.78 + sand * 0.52 + 0.48 * slow.b, 0.0, 1.0);
	tint = mix(tint, vec3(0.879, 0.833, 0.73), margin * wear);
	tint = mix(tint, vec3(0.997, 0.742, 0.235), max(stripes, stop) * wear);
	float shade = max(shadow(p - vec2(-28.0, 26.0), vec2(6.0, 8.0), 5.82), shadow(p - vec2(-12.0, 16.0), vec2(1.0), 6.82));
	tint *= (1.0 - 0.51 * seam) * (1.0 - shade) * (1.0 - 0.31 * smoothstep(13.78, 14.0, edge));
	ALBEDO = OUTPUT_IS_SRGB ? tint : tint * tint;
	ROUGHNESS = 0.86;
	SPECULAR = 0.16;
}
