shader_type spatial;
render_mode cull_disabled;

// Повторяемый бесшовный шум. Общие координаты мира сохраняют рисунок
// на границах участков и при повторной загрузке.
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform sampler2D contacts : hint_default_black, filter_nearest, repeat_disable;
varying vec3 land;
varying float steepness;

// Прямоугольное основание дома или ствол и крона ели.
// Затемнение повторяет склон и плавно исчезает вдали.
vec2 contact_shade(vec2 p, vec4 shape) {
	vec2 q = p - shape.xy;
	// Большая часть ячейки лежит за пределами силуэта.
	vec2 bound = shape.w > 0.0 ? shape.zw + vec2(7.0, 11.0) : shape.z * vec2(6.5, 10.5);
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
		float half_length = clamp(min(half_span.x, half_span.y) * 0.55, 2.0, 5.5);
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
	steepness = 1.0 - abs(NORMAL.y);
}

void fragment() {
	vec2 p = land.xz;
	float broad = texture(grain, p * 0.00038).r;
	float medium = texture(grain, p * 0.0038).r;
	float fine = texture(grain, p * 0.047).r;
	float variation = 0.47 * (broad - 0.5) + 0.32 * (medium - 0.5) + 0.20 * (fine - 0.5);
	vec3 tint = COLOR.rgb * (1.0 + variation);
	// На равнинах — чередование пастбищ и полей. На склонах проступает скала.
	vec2 parcel = mat2(vec2(0.92, 0.392), vec2(-0.392, 0.92)) * p / vec2(238.0, 131.0);
	parcel += (broad - 0.5) * vec2(0.21, 0.32);
	float crop = textureLod(grain, floor(parcel) * 0.187, 0.0).r;
	vec2 edge = abs(fract(parcel) - 0.5);
	float hedge = smoothstep(0.465, 0.50, max(edge.x, edge.y));
	float meadow = smoothstep(6.0, 30.0, land.y) * (1.0 - smoothstep(70.0, 150.0, land.y));
	meadow *= (1.0 - smoothstep(0.003, 0.025, steepness)) * smoothstep(0.28, 0.53, broad);
	meadow *= 1.0 - smoothstep(1800.0, 6200.0, length(VERTEX));
	vec3 field = mix(vec3(0.65, 0.83, 0.76), vec3(1.44, 1.16, 0.98), smoothstep(0.16, 0.86, crop));
	tint *= mix(vec3(1.0), field * (1.0 - hedge * 0.22), meadow);
	float rock = smoothstep(0.055, 0.43, steepness + (medium - 0.5) * 0.14);
	tint = mix(tint, vec3(0.36, 0.34, 0.32) * (1.0 + variation * 1.65), rock * 0.85);
	// Мелкие пятна травы и редкие борозды на пашне. Убираем борозды,
	// когда между ними остаётся всего несколько пикселей.
	float detail = 1.0 - smoothstep(85.0, 290.0, length(VERTEX));
	float fleck = texture(grain, p * 0.36 + vec2(fine, medium) * 0.26).r - 0.5;
	float furrow = dot(p, vec2(0.392, 0.92)) * 0.62 + medium * 0.3;
	float planted = meadow * (1.0 - hedge) * smoothstep(0.50, 0.68, crop);
	planted *= 1.0 - smoothstep(0.12, 0.36, fwidth(furrow));
	float rows = 0.2 - smoothstep(0.30, 0.50, abs(fract(furrow) - 0.5));
	tint *= 1.0 + detail * (0.26 * fleck + 0.045 * (fine - 0.5) + (0.04 + 0.05 * medium) * planted * rows);
	float nearby = 1.0 - smoothstep(320.0, 680.0, length(VERTEX));
	if (nearby > 0.0) {
		vec2 contact = ground_shade(p);
		// Вдоль стен видна утоптанная земля, под деревьями — хвоя.
		vec3 earth = vec3(0.46, 0.39, 0.29) + 0.30 * fleck + 0.13 * (fine - 0.5);
		float bare = smoothstep(0.0, 1.0, contact.y * (1.0 + (fine - 0.5) * 0.6 + fleck * 0.56));
		tint = mix(tint, earth, bare * nearby * 0.68);
		tint *= 1.0 - contact.x * nearby;
	}
	// Альфа цвета помечает дно и кромку. Вода переходит в мокрый
	// берег, не затрагивая пологие площадки на той же высоте.
	float wet = smoothstep(0.0, 0.25, 1.0 - COLOR.a) * (1.0 - smoothstep(-0.4, 4.8, land.y + 1.5 * (medium - 0.5)));
	tint = mix(tint, vec3(0.105, 0.33, 0.38), wet);
	NORMAL = normalize(mix(NORMAL, VIEW_MATRIX[1].xyz, wet));
	// Палитра задаётся в sRGB. В Forward+ расчёт освещения линейный.
	tint = clamp(tint, vec3(0.0), vec3(1.0));
	ALBEDO = OUTPUT_IS_SRGB ? tint : tint * tint;
	ROUGHNESS = mix(1.0, 0.15, wet);
}
