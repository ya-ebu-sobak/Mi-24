shader_type spatial;
render_mode unshaded, cull_disabled, skip_vertex_transform;
uniform sampler2D needles : filter_linear_mipmap, repeat_disable;
uniform bool detailed;
uniform float extent;
uniform sampler2D grid : filter_nearest, repeat_disable;

varying vec4 pattern;
varying vec3 shade;
varying vec2 across;

// Те же диагональ и индексация, что в Terrain.surface(). Сетка хранит z подряд.
float surface(vec2 point) {
	vec2 coord = (point.yx / extent + 0.5) * float(textureSize(grid, 0).x - 1);
	ivec2 cell = ivec2(coord);
	vec2 offset = fract(coord);
	int axis = 1;
	if (offset.x + offset.y > 1.0) {
		cell += ivec2(1);
		axis = -1;
		offset = 1.0 - offset;
	}
	float a = texelFetch(grid, cell, 0).r;
	float b = texelFetch(grid, cell + ivec2(axis, 0), 0).r;
	float c = texelFetch(grid, cell + ivec2(0, axis), 0).r;
	float h = a + dot(offset, vec2(b, c) - a);
	return min(a, min(b, c)) > 1.0 && h < 426.0 ? h : -1000.0;
}

void vertex() {
	vec3 root = (MODEL_MATRIX * vec4(VERTEX.x, 0.0, VERTEX.z, 1.0)).xyz;
	root.y = surface(root.xz);
	vec3 toward = CAMERA_POSITION_WORLD - root;
	float d = max(0.01, length(toward));
	vec2 side = vec2(toward.z, -toward.x) / max(0.001, length(toward.xz));
	across = side;
	// Над лесом боковой вид постепенно сменяется кроной сверху.
	float top = smoothstep(0.64, 0.975, toward.y / d);
	float height = root.y > 0.0 ? MODEL_MATRIX[1].y * VERTEX.y * (1.0 - smoothstep(3200.0, 4750.0, d)) : 0.0;
	float seed = fract(dot(root.xz, vec2(0.1273, 0.0419)));
	float radius = height * mix(0.48, 0.62, fract(seed * 7.1));
	vec3 point = root + vec3(side.x, 0.0, side.y) * (UV.x - 0.5) * radius;
	point.y += (0.472 + (0.5 - UV.y) * (1.0 - top)) * height;
	point.xz += top * (UV.y - 0.5) * vec2(-side.y, side.x) * radius;
	pattern = vec4(seed, top, dot(side, vec2(-0.467, 0.809)), smoothstep(180.0, 1050.0, d));
	shade = mix(vec3(0.064, 0.214, 0.187), vec3(0.250, 0.390, 0.162), seed);
	VERTEX = (VIEW_MATRIX * vec4(point, 1.0)).xyz;
}

void fragment() {
	float seed = pattern.x;
	float y = UV.y;
	float top = pattern.y;
	float side = pattern.z;
	float faraway = pattern.w;
	float x = UV.x - 0.5;
	float crown = length(UV - 0.5);
	float branch = fract(y * (7.0 + seed * 4.0) + seed * 3.0 - 0.6 * abs(x));
	float width = min(1.0, y * 1.41) * mix(0.245 + 0.205 * branch, 0.361, faraway);
	width *= 1.0 - smoothstep(0.79, 0.95, y);
	width = max(width, 0.018 * y);
	float edge = mix(width - abs(x), 0.415 - crown, top);
	float leaf = 0.96;
	float bark = abs(x) / 0.016;
	// Используем тот же атлас, что у одиночных елей. Вдали оставляем
	// крупный контур, чтобы мелкие ветки не мерцали на ходу.
	if (detailed && faraway < 1.0) {
		float panel = seed < 0.5 ? 0.625 : 0.875;
		float mirror = fract(seed * 4.76) < 0.5 ? 1.0 : -1.0;
		vec4 twig = texture(needles, vec2(panel + x * mirror * 0.249, y * 1.073));
		if (top > 0.0) {
			vec2 q = mat2(across, vec2(-across.y, across.x)) * (UV - 0.5) + 0.5;
			vec4 cap = texture(needles, q * vec2(0.5, 1.0));
			cap.a *= 1.0 - smoothstep(0.42, 0.46, crown);
			twig = mix(twig, cap, top);
		}
		float solid = twig.a - 0.41;
		solid = max(solid, (0.016 * y - abs(x)) * 22.0 - top);
		edge = mix(solid, edge * 3.0, faraway);
		leaf = mix(0.16 + 2.20 * twig.g, 1.0, faraway);
	}
	if (edge < 0.0) {
		discard;
	}
	float light = max(0.0, x * side * 1.5 + 0.24 - 0.39 * y);
	float row = mix(y, crown * 1.93, top);
	vec3 tint = (shade * (1.28 - row * 0.70 + 0.13*(1.0 - faraway) * branch) + vec3(0.31, 0.266, 0.104) * light) * leaf;
	if (y > 0.852 && top < 0.25 && bark < 1.08) {
		tint = vec3(0.199, 0.151, 0.113) * (1.34 - 0.83 * bark);
	}
	ALBEDO = OUTPUT_IS_SRGB ? tint : tint * tint;
}
