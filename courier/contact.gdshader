shader_type spatial;
render_mode blend_mix, unshaded, depth_draw_never;

uniform vec3 span;
varying vec2 ground;
varying float fade;
varying vec2 direction;

void vertex() {
	ground = VERTEX.xz;
	// Направление тени совпадает с уклоном света в пейзаже.
	direction = (vec3(0.5, 0.0, -0.8660254) * mat3(MODEL_MATRIX)).xz;
	fade = 1.0 - smoothstep(74.0, 134.0, length(MODELVIEW_MATRIX[3].xyz));
}

void fragment() {
	vec2 p = abs(ground);
	float d = length(max(p - span.xy + 0.31, 0.0)) - 0.31;
	float body = 1.0 - smoothstep(-0.31, 0.61, d);
	float edge = length(max(abs(ground - direction * 0.573) - span.xy + 0.28, 0.0)) - 0.28;
	float soft = 1.0 - smoothstep(-0.224, 0.742, edge);
	vec2 tire = (p - vec2(span.x - 0.07, span.z)) * vec2(1.5, 1.0);
	float foot = 1.0 - smoothstep(0.10, 0.56, length(tire));
	ALBEDO = OUTPUT_IS_SRGB ? vec3(0.046, 0.056, 0.063) : vec3(0.0015);
	ALPHA = min(0.958, 0.49 * body + 0.39 * foot + 0.264 * soft) * fade;
}
