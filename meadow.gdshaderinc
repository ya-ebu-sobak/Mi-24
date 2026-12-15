// Один и тот же рисунок на рельефе и на краю приподнятой дороги.
// Производные берём до ветвления по ширине дороги и высоте склона.
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;

float sample_grain(vec2 p, vec2 dx, vec2 dy, vec2 scale) {
	return textureGrad(grain, p * scale, dx * scale, dy * scale).r - 0.5;
}

vec4 ground_grain(vec2 p, vec2 dx, vec2 dy, float dist) {
	float broad = sample_grain(p, dx, dy, vec2(0.00028));
	float grove = sample_grain(p, dx, dy, vec2(0.0019));
	float tuft = sample_grain(p, dx, dy, vec2(0.021));
	float fleck = 0.0;
	if (dist < 260.0) {
		fleck = sample_grain(p, dx, dy, vec2(0.26)) * (1.0 - smoothstep(95.0, 260.0, dist));
	}
	return vec4(broad, grove, tuft, fleck);
}

vec3 meadow(vec2 p, vec2 dx, vec2 dy, float dist, float h, float steep, vec4 v) {
	float high = smoothstep(90.0, 282.0, h + 117.0 * v.x + 160.0 * steep);
	// В низинах трава сочнее, на открытых холмах выгорает до охры.
	float light = smoothstep(-0.401, 0.408, v.x + 0.39 * v.y + 0.119 * v.z - high * 0.26);
	vec3 grass = mix(vec3(0.13, 0.338, 0.223), vec3(0.512, 0.614, 0.296), light);
	grass *= mix(vec3(1.0), vec3(0.51, 0.81, 0.96), high);
	grass *= 1.0 + 0.235 * v.y + 0.271 * v.z;
	float plain = smoothstep(6.0, 23.0, h) * (1.0 - smoothstep(85.0, 157.0, h));
	plain *= (1.0 - smoothstep(0.004, 0.028, steep)) * smoothstep(-0.225, 0.042, v.x);
	plain *= 1.0 - smoothstep(3100.0, 7100.0, dist);
	if (plain > 0.0) {
		// В соседних рядах границы и ширина делянок не совпадают.
		mat2 turn = mat2(vec2(0.92, 0.392), vec2(-0.392, 0.92));
		vec2 local = turn * p;
		vec2 pixel = abs(turn * dx) + abs(turn * dy);
		vec2 parcel = local / vec2(247.0, 126.0) + vec2(0.25, 0.29) * v.x;
		float band = floor(parcel.y);
		float offset = fract(band * 0.618);
		float scale = 0.86 + offset * 0.54;
		parcel.x = parcel.x * scale + offset;
		float crop = textureLod(grain, floor(parcel) * 0.187, 0.0).r;
		vec2 border = abs(fract(parcel) - 0.5);
		float width = max(pixel.x * scale / 247.0, pixel.y / 126.0);
		float hedge = smoothstep(0.463 - min(0.093, width * 0.31), 0.499, max(border.x, border.y) + v.z * 0.015);
		plain *= 1.0 - smoothstep(0.082, 0.41, width);
		vec3 field = mix(vec3(0.207, 0.399, 0.204), vec3(0.59, 0.632, 0.264), smoothstep(0.22, 0.62, crop));
		field = mix(field, vec3(0.838, 0.655, 0.336), smoothstep(0.51, 0.82, crop));
		float rows = 0.5 - abs(fract(local.y * 0.27 + v.y * 0.19) * 2.0 - 1.0);
		rows *= 1.0 - smoothstep(0.36, 1.46, pixel.y);
		field *= 1.0 + 0.19 * v.x + 0.238 * v.y + 0.228 * v.z + rows * 0.14;
		field = mix(field, grass * vec3(0.57, 0.71, 0.72), hedge);
		grass = mix(grass, field, plain);
	}
	if (dist < 68.0) {
		float seed = sample_grain(p + 0.033 * v.w, dx, dy, vec2(2.65, 0.78));
		float blade = smoothstep(0.07, 0.34, seed + 0.35 * v.w);
		grass += (1.0 - smoothstep(17.0, 68.0, dist)) * (vec3(0.124, 0.109, 0.071) * blade - 0.028 + seed * 0.12);
	}
	return grass * (1.0 + v.w * 0.39);
}
