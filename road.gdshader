shader_type spatial;
// Одинаковое рассеяние света на обочине и рельефе даже при взгляде вдоль дороги.
render_mode cull_disabled, specular_schlick_ggx;

uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
varying vec3 land;

void vertex() {
	land = VERTEX;
}

// Доля краски на пиксель с учётом перспективы.
float stripe(float d, float half_width, float pixel) {
	float p = max(0.001, pixel);
	return clamp((half_width - d) / p + 0.5, 0.0, min(1.0, 2.0 * half_width / p));
}

void fragment() {
	ROUGHNESS = 0.95;
	ALBEDO = OUTPUT_IS_SRGB ? COLOR.rgb : COLOR.rgb * COLOR.rgb;
	if (COLOR.a < 0.5) {
		// Используем карту шума рельефа без дополнительных текстур.
		float dust = texture(grain, land.xz * 0.021).r - 0.5;
		float grit = texture(grain, land.xz * 0.28).r - 0.5;
		bool deck = COLOR.a > 0.12;
		vec2 uv = (COLOR.rg - 0.5) * vec2(deck ? 13.0 : 10.0, 10.0);
		vec2 pixel = fwidth(uv);
		// Производные нужны до ветвления по ширине полотна.
		vec2 dx = dFdx(land.xz);
		vec2 dy = dFdy(land.xz);
		float d = abs(uv.x);
		float fade = smoothstep(0.0, 1.0, COLOR.b);
		float shoulder = d + 0.56 * dust + 0.36 * grit;
		vec3 road = vec3(0.298, 0.303, 0.299) + 0.082 * dust + 0.083 * grit;
		road -= 0.023 * fade * (1.0 - smoothstep(0.1, 0.55, abs(abs(d - 1.7) - 0.7)));
		// На мосту та же полоса и тот же шаг штрихов. Вместо обочин
		// оставляем бетонные края в тени сплошного ограждения.
		if (deck) {
			vec3 concrete = vec3(0.416, 0.397, 0.37) + 0.095 * dust + 0.08 * grit;
			concrete *= 1.0 - 0.33 * smoothstep(5.45, 6.48, d);
			road = mix(road, concrete, smoothstep(4.5, 4.5 + max(pixel.x, 0.05), d));
			road -= 0.055 * stripe(abs(d - 4.5), 0.055, pixel.x);
		} else if (shoulder > 3.45) {
			vec3 gravel = vec3(0.425, 0.395, 0.32) + 0.21 * dust + 0.20 * grit;
			// Полотно приподнято на 15 см. Берём рисунок травы под ним
			// по лучу взгляда, ограничивая смещение у горизонта.
			vec3 eye = CAMERA_POSITION_WORLD - land;
			vec2 p = land.xz - eye.xz * (0.15 / max(eye.y, 0.125 * length(VERTEX)));
			float h = land.y - 0.15;
			vec3 border = mix(vec3(0.54, 0.48, 0.345), vec3(0.38, 0.459, 0.247), smoothstep(0.5, 10.0, h));
			border = mix(border, vec3(0.37, 0.42, 0.227), smoothstep(10.0, 100.0, h));
			border = mix(border, vec3(0.425, 0.402, 0.34), smoothstep(100.0, 270.0, h));
			float broad = textureGrad(grain, p * 0.00038, dx * 0.00038, dy * 0.00038).r - 0.5;
			float medium = textureGrad(grain, p * 0.0038, dx * 0.0038, dy * 0.0038).r - 0.5;
			float fine = textureGrad(grain, p * 0.047, dx * 0.047, dy * 0.047).r - 0.5;
			border *= 1.0 + broad * 0.47 + medium * 0.32 + fine * 0.245 + grit * 0.12;
			float grass = smoothstep(3.97, 4.88, shoulder);
			ROUGHNESS = mix(0.95, 1.0, grass * fade);
			vec3 verge = mix(gravel, border, grass);
			road = mix(road, verge, fade * smoothstep(3.45, 3.93, shoulder));
		}
		// На дальнем плане тонкие линии не мерцают.
		float dash = stripe(d, 0.075, pixel.x) * stripe(abs(uv.y), 1.65, pixel.y);
		float edge = stripe(abs(d - 3.23), 0.060, pixel.x);
		float paint = (dash + 0.6 * edge) * fade * (1.0 - smoothstep(95.0, 300.0, length(VERTEX)));
		road = mix(road, vec3(0.78, 0.76, 0.675), paint * (0.88 + 0.36 * grit));
		ALBEDO = OUTPUT_IS_SRGB ? road : road * road;
	}
}
