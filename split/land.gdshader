shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
#include "res://split/coast.gdshaderinc"

void fragment() {
	vec3 n = normalize(slope);
	vec3 color = COLOR.rgb * vec3(1.42, 1.43, 1.20);
	float shadow = 0.0;
	if (!simple) {
		vec2 p = point.xz;
		float h = point.y;
		vec4 broad = smooth_grain(p * 0.00088);
		vec2 q = p + 246.0 * (broad.zw - 0.5);
		vec4 grove = smooth_grain(TURN * q * 0.0036);
		vec4 crown = grain4(q * 0.016);
		vec4 grit = grain4(TURN * p * 0.061);
		vec4 fine = grain4(p * 0.19);
		vec4 v = 0.35 * broad + 0.29 * grove + 0.20 * crown + 0.11 * grit + 0.05 * fine;
		// Сопоставляем каждую точку с окружающим рельефом. Светлые
		// гребни следуют высотам плитки, тень ложится на ложбины.
		float ridge = clamp((h - sample_land(p, 3.7)) / 65.0, -1.0, 1.0);
		float shrubs = smoothstep(0.32, 0.695, v.r + h * 0.00007 - 0.07 * ridge);
		float mottling = (grit.r + crown.b + fine.a - 1.5) * 0.108;
		vec3 grass = mix(vec3(0.403, 0.536, 0.301), vec3(0.766, 0.661, 0.397), smoothstep(0.39, 0.754, v.g));
		vec3 pine = mix(vec3(0.086, 0.242, 0.185), vec3(0.307, 0.435, 0.228), smoothstep(0.24, 0.73, v.b));
		float crowns = smoothstep(0.38, 0.61, mix(grit.g, fine.r, 0.47));
		pine *= 0.805 + 0.303 * crowns + 0.137 * fine.g;
		color = mix(grass, pine, shrubs);
		color *= 1.0 + 0.38 * (v.a - 0.5) + mottling;
		// Светлый известняк на крутых склонах, галька у кромки моря.
		float height = smoothstep(520.0, 1440.0, h);
		float rough = 1.0 - n.y + 0.195 * height + 0.12 * ridge + (v.g - 0.5) * 0.17;
		float stone = smoothstep(0.064, 0.208, rough + 0.42 * mottling);
		vec4 lines = grain4(vec2(dot(p, vec2(0.0074, 0.0051)), h * 0.031 + v.b * 1.79));
		vec3 rock = mix(vec3(0.438, 0.449, 0.410), vec3(0.854, 0.813, 0.715), v.b + 0.22 * height);
		rock += vec3(0.266) * (lines.r - 0.5) + mottling;
		color = mix(color, rock, stone);
		float sand = 1.0 - smoothstep(0.35, 6.36, h + 8.6 * (v.g - 0.5));
		color = mix(color, vec3(0.794, 0.715, 0.545) + mottling, sand);
		color *= 1.0 + ridge * 0.106;
		n = normalize(n + (grit.rgb - 0.5) * (0.09 + stone * 0.14));
		shadow = shade(point);
	}
	float lit = smoothstep(-0.09, 0.72, dot(n, sunlight)) * (1.0 - 0.8 * shadow);
	color *= mix(vec3(0.394, 0.53, 0.746), vec3(1.36, 1.264, 1.086), lit);
	// Сохраняем оттенок на ярком камне.
	vec3 high = max(vec3(0.0), color - 0.71);
	color += high / (1.0 + 3.6 * high) - high;
	ALBEDO = daylight(color, point - CAMERA_POSITION_WORLD);
}
