shader_type spatial;
render_mode specular_disabled;

uniform sampler2D concrete : filter_linear_mipmap, repeat_enable;
uniform bool on_display = false;
varying vec2 ground;

void vertex() {
	ground = VERTEX.xz;
}

float grain(vec2 p) {
	vec3 q = fract(p.xyx * vec3(0.1031, 0.103, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

// Короткие мягкие тени остаются у пятен контакта даже в тени крыла.
float contact(vec2 p) {
	if (on_display) {
		vec2 d1 = abs(p - vec2(0.0, -3.02325)) - vec2(0.81, 0.58);
		vec2 d2 = abs(p - vec2(0.0, 1.99471)) - vec2(1.22, 0.58);
		float dist = min(length(max(d1, vec2(0.0))), length(max(d2, vec2(0.0))));
		return (1.0 - 0.68 * exp(-8.0 * dist)) * (1.0 - 0.18 * exp(-dot(p, p * vec2(0.12, 0.024))));
	}
	vec2 main = vec2(abs(p.x), p.y) - vec2(1.212, 1.331);
	vec2 nose = p - vec2(0.025, -2.674);
	float r = min(length(main * vec2(4.0, 3.2)), length(nose * vec2(5.5, 4.2)));
	float under = length((p - vec2(0.0, 0.12)) * vec2(0.425, 0.156));
	return (1.0 - 0.66 * exp(-r*r)) * (1.0 - 0.19 * exp(-under*under));
}

void fragment() {
	vec2 p = ground + vec2(2.2, 1.75);
	vec2 slab = vec2(3.0, 6.0);
	vec2 edge = abs(mod(p, slab) - slab * 0.5);
	vec2 gap = slab * 0.5 - edge;
	float aa = max(0.002, length(fwidth(ground)) * 0.46);
	float grainy = texture(concrete, p * 0.112).r;
	float stain = texture(concrete, p * 0.043).r;
	float joint = min(gap.x, gap.y) + (grainy - 0.5) * 0.085;
	float seams = 1.0 - smoothstep(0.002, 0.014 + aa, joint);
	float tone = 0.393 + 0.030 * grain(floor(p / slab)) + (grainy - 0.5) * 0.40 + (stain - 0.5) * 0.30;
	float tracks = abs(abs(ground.x + 0.38 * (stain - 0.5)) - 1.23);
	tone -= 0.045 * (1.0 - smoothstep(0.04, 0.28, tracks)) * smoothstep(0.38, 0.61, grainy);
	vec3 color = vec3(1.0, 0.985, 0.945) * tone;
	// Выцветшая разметка перрона.
	float parking = min(abs(ground.x), abs(abs(ground.x) - 11.8));
	float line = 1.0 - smoothstep(0.066, 0.074 + aa, parking + (grainy - 0.5) * 0.08);
	color = mix(color, vec3(0.79, 0.53, 0.16), line * smoothstep(0.38, 0.56, grainy));
	color *= 1.0 - (0.36 * seams + 0.08 * exp(-16.0 * abs(joint))) * (1.0 - smoothstep(0.03, 0.12, aa));
	float field = texture(concrete, p * vec2(0.009, 0.025)).r;
	vec3 grass = mix(vec3(0.304, 0.321, 0.18), vec3(0.395, 0.386, 0.25), smoothstep(0.39, 0.63, field));
	float verge = smoothstep(54.5, 55.0, max(abs(p.x), abs(p.y)) + 2.1 * (grainy - 0.5));
	ALBEDO = mix(color * contact(ground), grass * (0.51 + 0.98 * stain), verge);
}
