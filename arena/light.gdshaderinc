uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform vec3 sunlight;
uniform bool compat;
uniform bool simple;

const mat2 TURN = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));

vec4 grain4(vec2 p) {
	return texture(grain, (p + 0.5) / 128.0);
}

vec4 smooth_grain(vec2 p) {
	vec2 t = fract(p);
	return grain4(floor(p) + t * t * (3.0 - 2.0 * t));
}

// Все оттенки заданы в sRGB. В Forward+ переходим к линейному цвету.
vec3 palette(vec3 color) {
	vec3 c = clamp(color, vec3(0.0), vec3(1.0));
	if (compat) {
		return c;
	}
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

vec3 haze(vec3 color, vec3 path) {
	float range_m = length(path);
	vec3 ray = path / max(1.0, range_m);
	float facing = clamp(dot(vec3(ray.x, abs(ray.y), ray.z), sunlight), 0.0, 1.0);
	float falloff = mix(0.000144, 0.000064, smoothstep(0.05, 0.32, abs(ray.y)));
	float fog = 1.0 - exp(-range_m * falloff);
	vec3 vapor = mix(vec3(0.38, 0.651, 0.777), vec3(1.0, 0.76, 0.54), pow(facing, 6.0));
	vapor += vec3(0.12, 0.113, 0.088) * pow(facing, 45.0);
	return mix(color, vapor, fog);
}
