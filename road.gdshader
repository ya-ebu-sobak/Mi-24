shader_type spatial;
// Одинаковое рассеяние света на обочине и рельефе даже при взгляде вдоль дороги.
render_mode cull_disabled, specular_schlick_ggx;

#include "res://meadow.gdshaderinc"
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
	float dist = length(VERTEX);
	if (COLOR.a < 0.5) {
		// Используем карту шума рельефа без дополнительных текстур.
		float dust = texture(grain, land.xz * 0.021).r - 0.5;
		float grit = texture(grain, land.xz * 0.28).r - 0.5;
		float chip = texture(grain, land.xz * 3.56).r - 0.5;
		bool deck = COLOR.a > 0.12;
		vec2 uv = (COLOR.rg - 0.5) * vec2(deck ? 13.0 : 10.0, 10.0);
		vec2 pixel = fwidth(uv);
		// Производные нужны до ветвления по ширине полотна.
		vec2 dx = dFdx(land.xz);
		vec2 dy = dFdy(land.xz);
		float d = abs(uv.x);
		float fade = smoothstep(0.0, 1.0, COLOR.b);
		float shoulder = d + 0.56 * dust + 0.36 * grit;
		vec3 road = vec3(0.236, 0.284, 0.323) + 0.079 * dust + 0.087 * grit + 0.218 * chip;
		// Две матовые колеи на полосу, у кромки больше дорожной пыли.
		float worn = abs(abs(d - 1.7) - 0.7) + 0.047 * grit;
		road -= 0.043 * fade * (1.0 - smoothstep(0.09, 0.47, worn));
		road += vec3(0.096, 0.059, 0.025) * fade * smoothstep(2.75, 3.86, shoulder);
		ROUGHNESS = 0.91 + 0.086 * grit;
		// На мосту та же полоса и тот же шаг штрихов. Вместо обочин
		// оставляем бетонные края в тени сплошного ограждения.
		if (deck) {
			vec3 concrete = vec3(0.462, 0.454, 0.405) + 0.13 * dust + 0.11 * grit + 0.21 * chip;
			concrete *= 1.0 - 0.33 * smoothstep(5.45, 6.48, d);
			road = mix(road, concrete, smoothstep(4.5, 4.5 + max(pixel.x, 0.05), d));
			road -= 0.055 * stripe(abs(d - 4.5), 0.055, pixel.x);
		} else if (shoulder > 3.45) {
			vec3 gravel = vec3(0.53, 0.453, 0.326) + 0.25 * dust + 0.23 * grit + 0.29 * chip;
			gravel -= 0.178 * smoothstep(0.20, 0.43, 0.65 * grit + 0.85 * chip) * (1.0 - smoothstep(4.0, 65.0, dist));
			// Полотно приподнято на 15 см. Берём рисунок травы под ним
			// по лучу взгляда, ограничивая смещение у горизонта.
			vec3 eye = CAMERA_POSITION_WORLD - land;
			vec2 p = land.xz - eye.xz * (0.15 / max(eye.y, 0.125 * dist));
			float h = land.y - 0.15;
			vec4 v = ground_grain(p, dx, dy, dist);
			vec3 border = meadow(p, dx, dy, dist, h, 0.0, v);
			float grass = smoothstep(3.97, 4.88, shoulder);
			ROUGHNESS = mix(0.95, 1.0, grass * fade);
			vec3 verge = mix(gravel, border, grass);
			verge -= 0.062 * (1.0 - smoothstep(0.02, 0.21, abs(shoulder - 3.65)));
			road = mix(road, verge, fade * smoothstep(3.45, 3.93, shoulder));
		}
		// На дальнем плане тонкие линии не мерцают.
		float dash = stripe(d, 0.075, pixel.x) * stripe(abs(uv.y), 1.65, pixel.y);
		float edge = stripe(abs(d - 3.23), 0.060, pixel.x);
		float paint = (dash + 0.6 * edge) * fade * (1.0 - smoothstep(95.0, 300.0, dist));
		road = mix(road, vec3(0.89, 0.846, 0.726), paint * clamp(0.92 + 0.29 * grit + 0.36 * chip, 0.0, 1.0));
		ALBEDO = OUTPUT_IS_SRGB ? road : road * road;
	} else {
		// Стыки плит и потёки на гранях ограждений и опор.
		vec3 axis = abs(cross(dFdx(land), dFdy(land)));
		vec2 wall = axis.y > max(axis.x, axis.z) ? land.xz : vec2(axis.x > axis.z ? land.z : land.x, land.y);
		float joint = stripe(abs(fract(wall.x * 0.28) - 0.5), 0.008, fwidth(wall.x) * 0.28);
		float stain = texture(grain, wall * vec2(0.16, 0.036)).r - 0.5;
		float pores = texture(grain, wall * 1.74).r - 0.5;
		vec3 cement = COLOR.rgb + vec3(0.021, 0.044, 0.068);
		cement = max(vec3(0.0), cement + 0.169 * stain + 0.182 * pores - 0.152 * joint);
		ALBEDO = OUTPUT_IS_SRGB ? cement : cement * cement;
	}
}
