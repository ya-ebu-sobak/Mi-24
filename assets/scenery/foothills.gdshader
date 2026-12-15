shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;
#include "res://arena/light.gdshaderinc"

varying vec3 point;
varying vec3 slope;

void vertex() {
	point = VERTEX;
	slope = NORMAL;
	// Сохраняем направление и перспективу настоящих дальних вершин.
	// Сжимаем только глубину за границей острова, до отсечения камерой.
	vec3 path = point - CAMERA_POSITION_WORLD;
	float d = length(path);
	float beyond = max(0.0, d - 14800.0);
	float depth = min(d, 14800.0) + 6150.0 * beyond / (6150.0 + beyond);
	VERTEX = CAMERA_POSITION_WORLD + path * (depth / max(1.0, d));
}

void fragment() {
	vec3 n = normalize(slope);
	float h = point.y;
	vec2 uv = point.xz + vec2(0.29, -0.24) * h;
	vec4 mass = grain4(uv * 0.0024);
	vec4 strata = grain4(TURN * uv * 0.008);
	float v = dot(vec3(mass.r, mass.g, strata.b) - 0.5, vec3(0.53, 0.28, 0.29));
	if (!simple) {
		v += (grain4(uv * 0.021).r - 0.5) * 0.19;
	}
	n = normalize(n + vec3(mass.b - 0.5, v, strata.r - 0.5) * 0.22);
	float light = smoothstep(-0.13, 0.64, dot(n, sunlight) + 0.15 * v);
	float snow = smoothstep(3770.0, 5500.0, h + (n.y - 0.73) * 3720.0 + v * 1800.0);
	float timber = smoothstep(1050.0, 2550.0, h + 3400.0 * (0.86 - n.y) + v * 950.0);
	vec3 trees = mix(vec3(0.038, 0.17, 0.208), vec3(0.395, 0.51, 0.275), light);
	vec3 rock = mix(vec3(0.11, 0.195, 0.328), vec3(0.82, 0.663, 0.51), light);
	vec3 ice = mix(vec3(0.537, 0.673, 0.782), vec3(1.0, 0.913, 0.78), light);
	vec3 color = mix(mix(trees, rock, timber), ice, snow) * (0.98 + 0.38 * v);
	vec3 path = point - CAMERA_POSITION_WORLD;
	float facing = max(0.0, dot(normalize(path), sunlight));
	vec3 air = mix(vec3(0.53, 0.72, 0.841), vec3(1.0, 0.769, 0.544), pow(facing, 5.0));
	float mist = 1.0 - exp(-length(path) * mix(0.000059, 0.000029, smoothstep(0.0, 4520.0, h)));
	ALBEDO = palette(mix(color, air, mist));
}
