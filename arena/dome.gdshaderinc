#include "res://arena/light.gdshaderinc"

uniform bool clear_sky = false;

vec3 dome(vec3 ray) {
	ray.y = abs(ray.y);
	float facing = clamp(dot(ray, sunlight), 0.0, 1.0);
	float west = pow(facing, 5.0);
	vec3 horizon = mix(vec3(0.733, 0.854, 0.883), vec3(1.0, 0.769, 0.544), west);
	vec3 blue = mix(vec3(0.23, 0.52, 0.737), vec3(0.056, 0.18, 0.429), smoothstep(0.05, 0.9, ray.y));
	vec3 color = mix(horizon, blue, 1.0 - exp(-4.4 * ray.y));
	color += vec3(0.365, 0.207, 0.074) * pow(facing, 11.0);
	color += vec3(0.497, 0.315, 0.103) * pow(facing, 146.0);
	if (!clear_sky && ray.y > 0.035) {
		vec2 q = TURN * ray.xz / (ray.y + 0.08) * vec2(1.24, 2.03) + vec2(14.5, 34.2);
		vec4 warp = smooth_grain(1.55 * q);
		q += (warp.zw - 0.5) * 0.4;
		float v = 0.51 * smooth_grain(q).r + 0.265 * smooth_grain(TURN * q * 2.4).g;
		v += 0.142 * smooth_grain(q * 5.7).b + 0.083 * grain4(TURN * q * 12.2).a;
		if (!simple) {
			v += 0.07 * (grain4(q * 25.5).r - 0.5) + 0.04 * (grain4(q * 50.5).g - 0.5);
		}
		float cloud = smoothstep(0.48, 0.63, v) * smoothstep(0.065, 0.25, ray.y);
		float shade = smoothstep(0.52, 0.80, v + (warp.r - 0.4) * 0.18);
		vec3 white = mix(vec3(1.0, 0.985, 0.894), vec3(1.0, 0.825, 0.635), west);
		vec3 tint = mix(white, vec3(0.57, 0.634, 0.72) + vec3(0.20, 0.036, 0.0) * west, shade);
		color = mix(color, tint + vec3(0.32, 0.20, 0.11) * pow(facing, 42.0), cloud * 0.89);
	}
	color += vec3(0.496, 0.26, 0.094) * pow(facing, 1100.0);
	color = mix(color, vec3(1.0, 1.0, 0.954), smoothstep(0.99965, 0.99978, facing));
	return color;
}
