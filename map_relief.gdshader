shader_type canvas_item;
render_mode unshaded;

uniform vec2 extent = vec2(1.0);
uniform float level;
uniform bool preview;
uniform bool overview;

// Толщину линий храним в экранных пикселях. Там, где они сливаются,
// оставляем только крупные горизонтали.
float contour(float h, float step_m, float dh) {
	float d = abs(fract(h / step_m + 0.5) - 0.5) * step_m;
	float line = 1.0 - smoothstep(0.12, 1.10, d / dh);
	return line * (1.0 - smoothstep(0.105, 0.24, dh / step_m));
}

void fragment() {
	// В сетке Terrain первый индекс — X, второй — Z. Верх карты смотрит на +Z.
	vec2 p = (UV - 0.5) * extent;
	vec2 cell = TEXTURE_PIXEL_SIZE;
	vec2 uv = 0.5 + vec2(-p.y, p.x) * (1.0 - cell);
	float h = texture(TEXTURE, uv).r - level;
	vec2 du = vec2(cell.x, 0.0);
	vec2 dv = vec2(0.0, cell.y);
	vec2 north_south = vec2(texture(TEXTURE, uv + du).r, texture(TEXTURE, uv - du).r) - level;
	vec2 east_west = vec2(texture(TEXTURE, uv + dv).r, texture(TEXTURE, uv - dv).r) - level;
	float dz = north_south.x - north_south.y;
	float dx = east_west.x - east_west.y;
	float footprint = length(dFdx(uv) / cell);
	float dh = max(0.025, 0.5 * length(vec2(dx, dz)) * footprint);
	vec3 normal = normalize(vec3(-dx, -dz, 100.0));
	float lit = dot(normal, vec3(-0.613, 0.578, 0.538)) - 0.538;
	// Для окраски берём и соседние склоны. Линии высот остаются на исходной сетке.
	vec4 around = vec4(texture(TEXTURE, uv + 5.2 * du).r, texture(TEXTURE, uv - 5.2 * du).r,
			texture(TEXTURE, uv + 5.2 * dv).r, texture(TEXTURE, uv - 5.2 * dv).r);
	float tint = mix(h, dot(around, vec4(0.25)) - level, 0.36);
	vec3 grass = mix(vec3(0.132, 0.262, 0.241), vec3(0.299, 0.398, 0.304), smoothstep(0.0, 145.0, tint));
	vec3 cliffs = mix(vec3(0.377, 0.379, 0.307), vec3(0.441, 0.543, 0.591), smoothstep(375.0, 975.0, tint));
	vec3 land = mix(grass, cliffs, smoothstep(141.0, 450.0, tint));
	land += lit * vec3(0.171, 0.162, 0.123);
	if (!preview) {
		float spread = max(dh, 0.85 * fwidth(h));
		float major = contour(h, 160.0, spread);
		float minor = contour(h, 40.0, spread);
		land = mix(land, vec3(0.91, 0.822, 0.552), (0.19 * major + 0.106 * minor) * smoothstep(2.0, 22.0, h));
	}
	// Над сухими площадками резкий перепад высот не образует берега.
	vec2 low = min(north_south, east_west);
	float wet = smoothstep(0.0, 1.1, -min(h, min(low.x, low.y)));
	float depth = smoothstep(0.0, 14.0, -h);
	vec3 water = mix(vec3(0.146, 0.459, 0.584), vec3(0.068, 0.239, 0.389), depth);
	float coast = h / min(dh, 4.3);
	vec3 paper = mix(land, water, wet * (1.0 - smoothstep(-0.6, 0.6, coast)));
	float edge = 1.0 - smoothstep(0.12, 1.38, abs(coast));
	paper = mix(paper, vec3(0.453, 0.784, 0.823), wet * edge * (preview ? 0.26 : 0.43));
	if (overview) {
		// На обзорной карте над фоном остаются цветные значки и подписи.
		paper = mix(paper, vec3(0.058, 0.134, 0.165), 0.17);
	}
	COLOR = vec4(paper, COLOR.a);
}
