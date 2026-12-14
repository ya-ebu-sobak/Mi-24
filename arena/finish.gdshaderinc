// Толщина в метрах. Далёкие заклёпки и швы плавно исчезают.
float line(float d, float half_width, float pixel) {
	float aa = max(0.0001, pixel);
	return clamp((half_width - abs(d)) / aa + 0.5, 0.0, 1.0) * min(1.0, 2.0 * half_width / aa);
}

float seam(float d, float pixel) {
	return 0.49 * line(d, 0.010, pixel) - 0.25 * line(d - 0.019, 0.007, pixel);
}

float rivets(float d, float along, float pixel) {
	vec2 p = vec2(abs(d) - 0.047, mod(along, 0.132) - 0.066);
	return 0.56 * line(length(p), 0.009, pixel) - 0.29 * line(length(p + vec2(0.007)), 0.005, pixel);
}

float outline(vec2 p, vec2 size, float r) {
	vec2 q = abs(p) - size + r;
	return length(max(q, vec2(0.0))) + min(0.0, max(q.x, q.y)) - r;
}

// Бортовой номер. Размеры отсчитываем от высоты цифры.
float numeral(vec2 p) {
	vec2 q = p - vec2(0.339, 0.0);
	float zero = abs(outline(p + vec2(0.339, 0.0), vec2(0.219, 0.404), 0.16)) - 0.056;
	float shape;
	if (number == 1) {
		float stem = outline(q - vec2(0.025, 0.0), vec2(0.059, 0.46), 0.001);
		float cap = max(abs(q.y + 0.408 + 0.56 * q.x) - 0.064, abs(q.x + 0.076) - 0.126);
		cap = max(cap, -0.46 - q.y);
		shape = min(stem, cap);
	} else if (number == 4) {
		float top = max(abs(q.x + 0.205 + 0.50 * (q.y - 0.11)) - 0.064, abs(q.y + 0.153) - 0.307);
		float arm = outline(q - vec2(0.016, 0.109), vec2(0.295, 0.055), 0.007);
		float stem = outline(q - vec2(0.157, 0.1), vec2(0.056, 0.36), 0.001);
		shape = min(stem, min(arm, top));
	} else if (number == 2) {
		float arc = abs(outline(q + vec2(0.0, 0.209), vec2(0.219, 0.195), 0.145)) - 0.056;
		arc = max(arc, q.y - (q.x < 0.0 ? -0.215 : -0.098));
		float slope = max(abs(q.x + q.y * 0.93 - 0.121) - 0.079, abs(q.y - 0.128) - 0.248);
		slope = max(slope, abs(q.x) - 0.275);
		float foot = outline(q - vec2(0.007, 0.403), vec2(0.282, 0.057), 0.004);
		shape = min(arc, min(slope, foot));
	} else {
		vec2 half_digit = vec2(q.x, abs(q.y) - 0.202);
		float arc = abs(outline(half_digit, vec2(0.219, 0.202), 0.146)) - 0.056;
		shape = max(arc, min(-q.x - 0.056, 0.248 - abs(q.y)));
	}
	return min(zero, shape);
}
