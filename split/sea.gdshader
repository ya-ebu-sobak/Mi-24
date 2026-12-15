shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
#include "res://split/coast.gdshaderinc"

uniform float sea_floor;

void fragment() {
	vec3 eye = point - CAMERA_POSITION_WORLD;
	vec3 view = normalize(-eye);
	vec3 water = mix(vec3(0.022, 0.267, 0.372), vec3(0.106, 0.437, 0.508), 1.0 - view.y);
	if (!simple) {
		vec2 p = point.xz;
		vec4 current = smooth_grain(p * 0.00124);
		vec4 swell = grain4(TURN * p * vec2(0.0046, 0.011));
		vec4 wave = grain4((p + 65.0 * current.ba) * vec2(0.026, 0.118));
		vec4 chop = grain4(TURN * p * vec2(0.124, 0.26));
		vec2 ripple = 0.092 * (swell.rg - 0.5) + 0.19 * (wave.gb - 0.5) + 0.159 * (chop.rb - 0.5);
		vec3 normal = normalize(vec3(ripple.x, 1.0, ripple.y));
		vec3 reflected = reflect(-view, normalize(vec3(ripple.x * 0.236, 1.0, ripple.y * 0.236)));
		float rim = pow(1.0 - clamp(dot(view, normal), 0.0, 1.0), 2.1);
		// В плитке нет батиметрии. Смена оттенка привязана к близости суши.
		float shelf = smoothstep(sea_floor + 0.09, point.y + 0.72, sample_land(p + ripple * 125.0, 2.28));
		float edge = smoothstep(sea_floor + 0.13, point.y + 0.5, sample_land(p, 0.0));
		water = mix(water, vec3(0.042, 0.585, 0.552), shelf * 0.747);
		water = mix(water, vec3(0.536, 0.861, 0.739), edge);
		water += vec3(0.043, 0.073, 0.077) * (swell.b + wave.r + chop.g - 1.5) + vec3(0.072, 0.122, 0.122) * (current.r - 0.5);
		water = mix(water, dome(reflected), (0.101 + 0.49 * rim) * (1.0 - edge * 0.56));
		float foam = smoothstep(0.59, 0.93, edge + 0.34 * (wave.g - 0.5));
		water = mix(water, vec3(0.864, 0.926, 0.813), foam * (0.32 + 0.62 * chop.a));
		water *= 1.0 - 0.344 * shade(point);
	}
	ALBEDO = daylight(water, eye);
}
