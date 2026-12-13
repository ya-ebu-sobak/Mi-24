uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform bool simple = false;
uniform bool compat = false;

const vec3 SUN = vec3(-0.751, 0.345, 0.563);
const mat2 TURN = mat2(vec2(0.8, -0.6), vec2(0.6, 0.8));

vec4 noise4(vec2 p) {
	return texture(grain, p / 128.0);
}

// Для крупных пятен сглаживаем переход между соседними отсчётами.
vec4 soft_noise(vec2 p) {
	vec2 v = fract(p);
	return noise4(floor(p) + v * v * (3.0 - 2.0 * v) + 0.5);
}

// Палитра задана в sRGB. В Forward+ переводим в линейное пространство.
vec3 output_color(vec3 rgb) {
	vec3 c = clamp(rgb, vec3(0.0), vec3(1.0));
	if (compat) {
		return c;
	}
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

// Одинаковый горизонт в небе и на дальних горах.
vec3 air(vec3 ray) {
	float sun = clamp(dot(ray, SUN), 0.0, 1.0);
	vec3 horizon = mix(vec3(0.660, 0.784, 0.873), vec3(1.0, 0.886, 0.734), sun * sun * sun);
	float rise = 1.0 - exp(-4.0 * max(0.0, ray.y));
	vec3 sky = mix(horizon, vec3(0.124, 0.329, 0.594), rise);
	sky += vec3(0.357, 0.315, 0.245) * pow(sun, 16.0);
	return sky + vec3(1.0, 0.94, 0.73) * smoothstep(0.99978, 0.99996, sun);
}
