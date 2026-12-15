shader_type spatial;

uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
varying vec3 point;
varying float level;

void vertex() {
	point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	level = VERTEX.y + 0.5;
}

void fragment() {
	// На балках и бетоне та же фактура, что на боковинах настила.
	vec2 p = point.xz + point.y * vec2(0.71, -0.66);
	float stain = texture(grain, p * 0.16).r - 0.5;
	float chip = texture(grain, p * 1.65).r - 0.5;
	vec3 tint = COLOR.rgb * (0.9 + 0.12 * level + 0.23 * stain + 0.27 * chip);
	bool amber = COLOR.r > 0.8;
	ALBEDO = OUTPUT_IS_SRGB ? tint : tint * tint;
	ROUGHNESS = amber ? 0.36 : 0.84;
	if (amber) {
		EMISSION = ALBEDO * 0.18;
	}
}
