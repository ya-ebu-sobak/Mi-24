#include "res://arena/dome.gdshaderinc"

// Сохраняем направление и фазу узора в географической сетке.
const mat2 ATLAS_TURN = mat2(vec2(0.8, -0.6), vec2(0.6, 0.8));

vec4 noise4(vec2 p) {
	return grain4(p - 0.5);
}

// Палитра неба на горизонте с более прозрачным воздухом под камерой.
// Последние километры плавно скрывают внешний край загруженной сетки.
vec3 aerial(vec3 base, vec3 horizon, vec3 ray, float dist, float mist_end) {
	float density = mix(0.000052, 0.000017, smoothstep(0.08, 0.63, -ray.y));
	float fade = smoothstep(0.47, 1.0, dist / mist_end);
	float overhead = 0.73 * smoothstep(0.24, 0.86, -ray.y) * (1.0 - fade);
	vec3 mist = mix(horizon, vec3(0.592, 0.749, 0.819), overhead);
	return mix(mist, base, exp(-dist * density) * (1.0 - fade));
}
