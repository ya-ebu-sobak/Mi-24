shader_type spatial;
render_mode cull_disabled;

// Повторяемый бесшовный шум. Общие координаты мира сохраняют рисунок
// на границах участков и при повторной загрузке.
#include "res://meadow.gdshaderinc"
uniform sampler2D grove_shade : hint_default_black, filter_linear_mipmap, repeat_disable;
uniform sampler2D contacts : hint_default_black, filter_nearest, repeat_disable;
varying vec3 land;
varying vec3 slope;

// Прямоугольное основание дома или ствол и крона ели.
// Затемнение повторяет склон и плавно исчезает вдали.
vec2 contact_shade(vec2 p, vec4 shape) {
	vec2 q = p - shape.xy;
	// Большая часть ячейки лежит за пределами силуэта.
	vec2 bound = shape.w > 0.0 ? shape.zw + vec2(11.0, 19.0) : shape.z * vec2(6.5, 10.5);
	if (any(greaterThan(abs(q), bound))) {
		return vec2(0.0);
	}
	// Направление света совпадает с поворотом солнца в world.gd.
	// Мягкая проекция на землю без отдельного прохода карты теней.
	vec2 sun = vec2(0.5, -0.8660254);
	vec2 normal = vec2(0.8660254, 0.5);
	if (shape.w > 0.0) {
		vec2 half_span = shape.zw;
		float wall = length(max(abs(q) - half_span, vec2(0.0)));
		float shade = 1.0 - min(1.0, wall * 0.33);
		// Силуэт прямоугольника вдоль луча с мягким краем.
		float half_length = clamp(min(half_span.x, half_span.y) * 1.3, 4.0, 9.8);
		vec2 local = q - sun * half_length;
		vec2 plane = abs(local) - half_span - abs(sun) * half_length;
		float corner = abs(dot(local, normal)) - dot(half_span, normal);
		float shadow = 1.0 - smoothstep(-1.1, 1.1, max(max(plane.x, plane.y), corner));
		return vec2(0.23 * shade * shade + 0.27 * shadow, 1.0 - smoothstep(0.55, 1.9, wall));
	}
	q /= shape.z;
	float root = 1.0 - smoothstep(0.0, 1.05, length(q));
	float along = dot(q, sun);
	float radius = length(vec2(dot(q, normal), (along - 4.75) * 0.48));
	float crown = 1.0 - smoothstep(1.0, 2.8, radius);
	return vec2(0.29 * root + 0.30 * crown, 0.83 * (1.0 - smoothstep(0.45, 1.67, length(q))));
}

vec2 ground_shade(vec2 p) {
	int side = textureSize(contacts, 0).x;
	ivec2 cell = ivec2(floor(p / 64.0)) + ivec2(side / 2);
	if (any(lessThan(cell, ivec2(0))) || any(greaterThanEqual(cell, ivec2(side)))) {
		return vec2(0.0);
	}
	vec4 entry = texelFetch(contacts, cell, 0);
	if (entry.z == 0.0) {
		return vec2(0.0);
	}
	if (entry.z > 0.0) {
		return contact_shade(p, entry);
	}
	ivec2 span = ivec2(entry.xy);
	// Переходим к соседнему элементу без деления на каждой итерации.
	ivec2 next = ivec2(span.x % side, span.x / side);
	vec2 shade = vec2(0.0);
	for (int id = span.x; id < span.y; id++) {
		vec4 shape = texelFetch(contacts, next, 0);
		next.x++;
		if (next.x == side) {
			next.x = 0;
			next.y++;
		}
		shade = max(shade, contact_shade(p, shape));
	}
	return shade;
}

void vertex() {
	land = VERTEX;
	slope = NORMAL;
}

void fragment() {
	vec2 p = land.xz;
	vec2 dx = dFdx(p);
	vec2 dy = dFdy(p);
	float dist = length(VERTEX);
	vec4 v = ground_grain(p, dx, dy, dist);
	vec3 n = normalize(slope);
	float steep = 1.0 - abs(n.y);
	float h = land.y;
	vec3 tint = meadow(p, dx, dy, dist, h, steep, v);

	// Слои камня следуют за высотой, а не растягиваются по стене.
	vec2 front = vec2(p.x, h + p.x * 0.53);
	vec2 side = vec2(p.y, h - p.y * 0.36);
	vec2 fx = dFdx(front);
	vec2 fy = dFdy(front);
	vec2 sx = dFdx(side);
	vec2 sy = dFdy(side);
	float ridge = smoothstep(270.0, 640.0, h);
	if (ridge > 0.0 || steep > 0.026) {
		float blend = n.x * n.x / max(0.08, dot(n.xz, n.xz));
		float a = sample_grain(front, fx, fy, vec2(0.00119, 0.00040));
		float b = sample_grain(side, sx, sy, vec2(0.00137, 0.00051));
		float seam = mix(a, b, blend);
		float c = sample_grain(front, fx, fy, vec2(0.0063, 0.0031));
		float d = sample_grain(side, sx, sy, vec2(0.0071, 0.0029));
		float shard = mix(c, d, blend);
		float crag = v.y * 0.34 + v.z * 0.23 + seam * 0.66 + shard * 0.33;
		float split = seam + shard * 0.34 + v.x * 0.17;
		float cleft = 1.0 - smoothstep(0.009, 0.102, abs(split));
		cleft *= smoothstep(-0.42, 0.15, v.y - v.x * 0.7);
		float stone = smoothstep(0.182, 0.419, steep + crag * 0.294 + ridge * 0.198);
		stone *= smoothstep(0.026, 0.06, steep + ridge);
		n = normalize(n + vec3(crag, seam * 0.43 - 0.184 * cleft, shard * 0.57 - v.y) * (0.46 * stone));
		float warm = smoothstep(-0.17, 0.82, dot(n, vec3(-0.467, 0.358, 0.809)) + 0.29 * crag);
		vec3 rock = mix(vec3(0.182, 0.269, 0.364), vec3(0.494, 0.453, 0.421), warm);
		rock *= 1.01 + 0.401 * crag + 0.396 * v.x + 0.162 * shard + 0.108 * v.z - 0.139 * cleft;
		tint = mix(tint, rock, stone);
		float snow = smoothstep(571.0, 874.0, h + (n.y - 0.69) * 490.0 + crag * 181.0 + v.x * 162.0);
		vec3 ice = mix(vec3(0.60, 0.749, 0.843), vec3(0.78, 0.811, 0.817), warm);
		tint = mix(tint, ice * (1.0 + 0.24 * crag), snow);
	}

	// Метка в альфа-канале отделяет сухие низины от морского берега.
	float shore = smoothstep(0.0, 0.25, 1.0 - COLOR.a);
	float wet = 0.0;
	if (shore > 0.0) {
		float line = h + 1.05 * v.y + 0.82 * v.z + 0.34 * v.w;
		vec3 sand = vec3(0.772, 0.652, 0.443) + 0.18 * v.y + 0.17 * v.z + 0.23 * v.w;
		if (dist < 135.0) {
			float grit = sample_grain(p, dx, dy, vec2(1.12));
			float pebble = smoothstep(0.153, 0.31, grit + 0.81 * v.w + 0.26 * v.z);
			pebble *= 1.0 - smoothstep(32.0, 135.0, dist);
			sand = mix(sand + 0.14 * grit, vec3(0.434, 0.412, 0.38) + 0.6 * grit, pebble);
		}
		sand *= 0.74 + 0.26 * smoothstep(-0.25, 1.4, line);
		tint = mix(tint, sand, shore * (1.0 - smoothstep(1.12, 4.65, line)));
		wet = shore * (1.0 - smoothstep(-0.4, 0.21, mix(h, line, 0.31)));
		tint = mix(tint, vec3(0.351, 0.661, 0.624), wet);
	}
	tint *= vec3(1.0) - vec3(0.62, 0.53, 0.43) * texture(grove_shade, land.xz / 24000.0 + 0.5).r * smoothstep(1.0, 3.0, h) * (1.0 - smoothstep(360.0, 425.0, h));
	float nearby = 1.0 - smoothstep(320.0, 680.0, dist);
	if (nearby > 0.0) {
		vec2 contact = ground_shade(p);
		// Вдоль стен видна утоптанная земля, под деревьями — хвоя.
		vec3 earth = vec3(0.46, 0.39, 0.29) + 0.30 * v.w + 0.13 * v.z;
		float bare = smoothstep(0.0, 1.0, contact.y * (1.0 + v.z * 0.6 + v.w * 0.56));
		tint = mix(tint, earth, bare * nearby * 0.68);
		tint *= 1.0 - contact.x * nearby;
	}
	n = normalize(n + vec3(v.z, 0.0, v.w) * 0.087);
	NORMAL = normalize(mat3(VIEW_MATRIX) * mix(n, vec3(0.0, 1.0, 0.0), wet));
	// Палитра задаётся в sRGB. В Forward+ расчёт освещения линейный.
	tint = clamp(tint, vec3(0.0), vec3(1.0));
	ALBEDO = OUTPUT_IS_SRGB ? tint : tint * tint;
	ROUGHNESS = mix(1.0, 0.45, wet);
}
