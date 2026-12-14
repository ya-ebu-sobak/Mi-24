shader_type spatial;
render_mode cull_disabled;

uniform sampler2D needles : source_color, filter_linear_mipmap, repeat_disable;
varying vec3 shade;

void vertex() {
	// Оттенок и поворот зависят только от положения дерева в мире.
	vec2 place = MODEL_MATRIX[3].xz;
	float seed = fract(dot(place, vec2(0.6177, 0.1928)));
	float angle = seed * TAU;
	float s = sin(angle);
	float c = cos(angle);
	mat2 turn = mat2(vec2(c, s), vec2(-s, c));
	if (COLOR.a > 0.5) {
		float spread = fract(seed * 13.57);
		float tier = clamp(0.5 + VERTEX.y * 0.18, 0.0, 1.0);
		VERTEX.xz *= mix(0.83 + 0.17 * spread, 0.85 + 0.15 * fract(seed * 3.47), tier);
		VERTEX.y += (fract(seed * 18.89) - 0.5) * min(1.0, length(VERTEX.xz)) * 0.57;
		if (UV.x > 0.5 && seed > 0.5) {
			UV.x = 1.5 - UV.x;
		}
	}
	VERTEX.xz = turn * VERTEX.xz;
	NORMAL.xz = turn * NORMAL.xz;
	shade = mix(vec3(0.57, 0.8, 1.09), vec3(1.28, 1.09, 0.84), fract(seed * 7.9));
}

void fragment() {
	vec4 leaf = texture(needles, UV, -0.24);
	ALBEDO = leaf.rgb * shade * COLOR.rgb * (OUTPUT_IS_SRGB ? vec3(0.89, 0.95, 1.02) : vec3(0.79, 0.90, 1.07));
	ALPHA = leaf.a;
	// У самого ребра сначала исчезают тёмные просветы, потом светлые кончики.
	vec3 face = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	float edge = 1.0 - smoothstep(0.08, 0.38, abs(dot(face, VIEW)));
	float light = min(1.0, leaf.g * (OUTPUT_IS_SRGB ? 1.68 : 4.0));
	ALPHA_SCISSOR_THRESHOLD = 0.28 + COLOR.a * edge * (1.17 - 0.43 * light);
	ROUGHNESS = 1.0;
	SPECULAR = 0.08;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}
