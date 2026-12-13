shader_type spatial;
render_mode cull_disabled;

// Повторяемый бесшовный шум. Общие координаты мира сохраняют рисунок
// на границах участков и при повторной загрузке.
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
varying vec3 land;
varying float steepness;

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
