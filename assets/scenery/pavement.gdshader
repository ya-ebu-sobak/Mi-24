shader_type spatial;
render_mode cull_disabled;

uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
varying vec3 paint;

void vertex() {
	paint = COLOR.rgb;
}

float band(float d, float width, float pixel) {
	float span = max(0.001, pixel);
	return clamp((width - d) / span + 0.5, 0.0, min(1.0, 2.0 * width / span));
}

void fragment() {
	vec2 p = UV;
	vec2 q = abs(p);
	vec2 pixel = fwidth(p);
	float r = length(p);
	float span = max(0.001, fwidth(r));
	vec3 grain3 = texture(grain, p * 0.068).rgb - 0.5;
	float sand = texture(grain, p * 0.48).r - 0.5;
	float stain = texture(grain, p * 0.009).b - 0.5;
	vec2 joint = abs(fract(p / 3.0 + 0.5) - 0.5) * 3.0;
	float gap = max(band(joint.x, 0.017, pixel.x), band(joint.y, 0.017, pixel.y));
	float slab = textureLod(grain, (floor(p / 3.0) + 0.5) / 128.0, 0.0).r - 0.5;
	float brightness = 0.055 * slab + 0.079 * grain3.r + 0.21 * sand + 0.095 * stain;
	vec3 color = mix(vec3(0.28, 0.324, 0.359), vec3(0.49, 0.48, 0.436), smoothstep(9.7, 10.1, r));
	color += brightness * (1.0 - smoothstep(0.1, 3.0, span));
	color -= 0.067 * (1.0 - smoothstep(0.0, 6.7, r + stain));
	// Внутренняя буква и кольцо сохраняют толщину при наклоне камеры.
	float h = max(band(abs(q.y - 2.07), 0.63, pixel.y) * band(q.x, 3.54, pixel.x),
			band(q.x, 0.66, pixel.x) * band(q.y, 2.07, pixel.y));
	float stripe = max(h, band(abs(r - 9.68), 0.43, span));
	stripe = max(stripe, band(abs(r - 8.84), 0.062, span));
	float tick = abs(atan(q.y + 0.0001, q.x) - 0.785398);
	float mark = band(abs(r - 11.84), 0.62, span) * band(abs(tick - 0.785398) * r, 0.19, span);
	float wear = clamp(0.90 + 0.18 * grain3.z + 0.45 * sand + 0.28 * stain, 0.26, 1.0);
	color = mix(color, paint, max(stripe, mark) * wear);
	float rim = band(abs(r - 13.22), 0.22, span);
	float arc = 24.0 * tick / 3.141593;
	float fade = 1.0 - smoothstep(0.32, 1.3, span);
	float section = mix(0.5, step(0.5, fract(arc)), fade);
	vec3 enamel = mix(vec3(0.865, 0.278, 0.118), vec3(0.975, 0.919, 0.738), section);
	color = mix(color, enamel, wear * rim);
	color *= 1.0 - max(0.58 * gap, smoothstep(13.71, 14.0, r) * 0.42);
	ALBEDO = OUTPUT_IS_SRGB ? color : color * color;
	ROUGHNESS = clamp(0.9 - 0.16 * stripe + 0.055 * stain, 0.6, 1.0);
	SPECULAR = 0.12;
}
