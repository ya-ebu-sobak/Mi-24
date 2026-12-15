#include "res://arena/light.gdshaderinc"

varying vec3 point;

void vertex() {
	point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

#ifdef RIPPLES
uniform sampler2D heights : repeat_disable, filter_nearest;
uniform float world_size;
uniform sampler2D scene : hint_screen_texture, repeat_disable, filter_linear;
uniform sampler2D depths : hint_depth_texture, repeat_disable, filter_nearest;

// Массив высот хранится по столбцам. Разбиваем ячейку на те же треугольники,
// что и Terrain.surface(), чтобы мелководье шло точно по берегу.
float floor_height(vec2 p) {
	int n = textureSize(heights, 0).x - 1;
	vec2 pos = clamp((p.yx / world_size + 0.5) * float(n), vec2(0.0), vec2(float(n) - 0.001));
	ivec2 cell = ivec2(pos);
	vec2 f = fract(pos);
	float a = texelFetch(heights, cell + ivec2(1, 0), 0).r;
	float b = texelFetch(heights, cell + ivec2(0, 1), 0).r;
	float w = 1.0 - f.x - f.y;
	ivec2 corner = cell + (w < 0.0 ? ivec2(1) : ivec2(0));
	vec2 xy = w < 0.0 ? vec2(1.0) - f.yx : f;
	return dot(vec3(a, b, texelFetch(heights, corner, 0).r), vec3(xy, abs(w)));
}

// Обратная глубина в пространстве камеры. Фон не пересекает луч.
float inverse_depth(vec2 uv, vec2 proj) {
	float depth = textureLod(depths, uv, 0.0).r;
	float z = compat ? depth * 2.0 - 1.0 : depth;
	return depth > 0.0 ? (proj.y + z) * proj.x : 0.0;
}

// Идём от воды к точке схода отражённого луча в экранной проекции.
// Доля t соответствует пути t/(1-t) от камеры до воды. Пропускаем
// предметы перед водой. На границе экрана плавно переходим к цвету неба.
vec3 mirror(vec3 pos, vec3 ray, mat4 projection, vec3 sky) {
	vec3 start = (projection * vec4(pos, 1.0)).xyw;
	vec3 finish = (projection * vec4(ray, 0.0)).xyw;
	vec2 proj = vec2(1.0 / projection[3].z, projection[2].z);
	float lo = 0.0;
	float hi = 1.0;
	for (int i = 1; i <= 10; i++) {
		float t = float(i) / 10.02;
		vec3 q = mix(start, finish, t);
		if (max(abs(q.x), abs(q.y)) > q.z * 1.10) {
			break;
		}
		float inv = inverse_depth(q.xy / q.z * 0.5 + 0.5, proj);
		if (inv * start.z <= 1.001 && inv * q.z >= 1.0 - t) {
			hi = t;
			break;
		}
		lo = t;
	}
	if (hi < 1.0) {
		for (int j = 0; j < 4; j++) {
			float t = (lo + hi) * 0.5;
			vec3 q = mix(start, finish, t);
			float inv = inverse_depth(q.xy / q.z * 0.5 + 0.5, proj);
			if (inv * start.z <= 1.001 && inv * q.z >= 1.0 - t) {
				hi = t;
			} else {
				lo = t;
			}
		}
	}
	vec3 q = mix(start, finish, hi);
	vec2 uv = q.xy / max(q.z, 0.001) * 0.5 + 0.5;
	float edge = 0.5 - max(abs(uv.x - 0.5), abs(uv.y - 0.5));
	if (edge <= -0.05 || q.z <= 0.0 || (hi == 1.0 && textureLod(depths, uv, 0.0).r > 0.0)) {
		return sky;
	}
	vec3 color = textureLod(scene, uv, 0.0).rgb;
	return mix(sky, compat ? color : sqrt(max(vec3(0.0), color)), smoothstep(-0.05, 0.0, edge));
}
#endif

void fragment() {
	vec3 path = CAMERA_POSITION_WORLD - point;
	vec3 view = normalize(path);
	float range_m = length(path);
	vec2 ripple = vec2(0.0);
	vec3 tint = vec3(0.016, 0.289, 0.365);
	float shallows = 0.0;
#ifdef RIPPLES
	vec2 p = point.xz;
	vec4 swell = grain4(TURN * p * vec2(0.015, 0.036));
	vec4 wave = grain4(p * vec2(0.089, 0.37));
	vec4 chop = grain4(TURN * p * vec2(0.42, 0.94));
	chop += (grain4(p * vec2(1.57, 4.21)) - 0.5) * 0.72 * (1.0 - smoothstep(15.0, 145.0, range_m));
	ripple = (wave.rg - 0.5) * vec2(0.108, 0.178) + (swell.gb - 0.5) * 0.078 + (chop.gb - 0.5) * 0.111;
	float depth = max(0.0, point.y - floor_height(p));
	shallows = 1.0 - smoothstep(0.0, 3.1, depth * (0.87 + 0.26 * wave.r));
	tint = mix(tint, vec3(0.04, 0.391, 0.431), 1.0 - smoothstep(2.5, 16.0, depth));
	tint = mix(tint, vec3(0.385, 0.757, 0.714), shallows);
	tint += vec3(0.066, 0.086, 0.084) * (swell.a + wave.b + chop.a - 1.5);
	float lip = 1.0 - smoothstep(0.0, 0.64, depth + 0.3 * (wave.b - 0.5));
	tint = mix(tint, vec3(0.851, 0.892, 0.738), lip * (0.22 + 0.39 * chop.g));
#endif
	vec3 normal = normalize(vec3(ripple.x, 1.0, ripple.y));
	vec3 reflected = reflect(-view, normal);
	float facing = clamp(dot(reflected, sunlight), 0.0, 1.0);
	float angle = clamp(dot(view, normal), 0.0, 1.0);
	float rim = pow(1.0 - angle, 2.3);
	vec3 horizon = mix(vec3(0.733, 0.854, 0.883), vec3(1.0, 0.769, 0.544), pow(facing, 5.0));
	vec3 sky = mix(horizon, vec3(0.23, 0.52, 0.737), 1.0 - exp(-4.4 * abs(reflected.y)));
	vec3 image = sky;
#ifdef RIPPLES
	if (view.y > 0.0 && view.y < 0.80 && range_m < 13200.0) {
		vec3 ray = mix(view * vec3(-1.0, 1.0, -1.0), reflected, 0.14);
		ray.y = max(0.15 * view.y, ray.y);
		image = mirror(VERTEX, mat3(VIEW_MATRIX) * ray * range_m, PROJECTION_MATRIX, sky);
		image = mix(image, sky, max(smoothstep(0.54, 0.80, view.y), smoothstep(7400.0, 13200.0, range_m)));
	}
#endif
	tint += vec3(0.19, 0.125, 0.08) * pow(facing, 18.0);
	vec3 color = mix(tint, image * vec3(0.87, 0.984, 0.99), (0.085 + rim * 0.696) * (1.0 - 0.52 * shallows));
	float glint = 2.5 * pow(facing, 1400.0) + 0.34 * pow(facing, 240.0);
	color = mix(color, vec3(1.0, 0.931, 0.748), min(1.0, glint * 1.3));
	color += vec3(0.2, 0.18, 0.24) * max(0.0, glint - 0.8);
	// Дальняя дымка не зависит от глубины загруженных участков дна.
	float west = pow(clamp(dot(-view, sunlight), 0.0, 1.0), 5.0);
	vec3 air = mix(vec3(0.53, 0.72, 0.841), vec3(1.0, 0.769, 0.544), west);
	color = mix(color, air, 1.0 - exp(-0.000064 * range_m));
	color = mix(color, sky, smoothstep(17000.0, 21800.0, -VERTEX.z));
	if (view.y < 0.0) {
		color = mix(vec3(0.009, 0.075, 0.113), vec3(0.025, 0.19, 0.215), clamp(dot(-view, normal), 0.0, 1.0));
	}
	vec3 final_rgb = palette(color);
#ifdef RIPPLES
	// У кромки подмешиваем мокрый песок. До границы подгрузки дно уже скрыто.
	if (depth < 0.34 && range_m < 2200.0 && view.y > 0.0) {
		float sand = 1.0 - smoothstep(0.0, 0.34, depth * (1.0 + 0.55 * wave.g));
		float near = 1.0 - smoothstep(1200.0, 2200.0, range_m);
		final_rgb = mix(final_rgb, textureLod(scene, SCREEN_UV, 0.0).rgb, sand * near);
	}
	ALPHA = 1.0;
#endif
	ALBEDO = final_rgb;
}
