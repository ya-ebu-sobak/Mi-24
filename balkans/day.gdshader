shader_type sky;
#include "res://balkans/air.gdshaderinc"

void sky() {
	vec3 ray = EYEDIR;
	vec3 color = air(ray);
	if (ray.y > 0.045) {
		// Высокий слой облаков. Края освещены сильнее, чем середина.
		vec2 p = ray.xz / (ray.y + 0.12);
		vec2 q = TURN * p * vec2(1.48, 2.17) + vec2(48.6, 21.3);
		vec4 drift = soft_noise(q * 1.38 + 13.0);
		q += (drift.rg - 0.5) * 0.53;
		float density = soft_noise(q).r * 0.49 + soft_noise(TURN * q * 2.6).g * 0.28;
		density += soft_noise(q * 5.1).a * 0.23;
		density += (noise4(TURN * q * 13.5).b - 0.5) * 0.132;
		if (!simple) {
			density += (noise4(q * 29.0).g - 0.5) * 0.098;
			density += (noise4(q * 67.0).r - 0.5) * 0.054;
		}
		float distance_fade = smoothstep(0.045, 0.287, ray.y);
		float cloud = smoothstep(0.484, 0.669, density) * distance_fade;
		float side = smoothstep(0.31, 0.95, dot(ray, SUN));
		float shadow = smoothstep(0.56, 0.835, density + (drift.b - 0.5) * 0.126);
		vec3 tint = mix(vec3(1.0, 0.996, 0.96), vec3(0.623, 0.727, 0.821), shadow);
		tint += vec3(0.085, 0.046, 0.012) * side;
		color = mix(color, tint, 0.90 * cloud);
	}
	COLOR = output_color(color);
}
