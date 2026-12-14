shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never, fog_disabled;

uniform float size_factor = 1.0;
uniform float power;
uniform float phase;
varying float visibility;

void vertex() {
	// Одна полоса поворачивается к камере вокруг продольной оси.
	vec3 eye = transpose(mat3(MODELVIEW_MATRIX)) * (-MODELVIEW_MATRIX[3].xyz);
	eye -= vec3(0.0, 0.07, 5.14);
	vec2 side = vec2(eye.y, -eye.x) / max(length(eye.xy), 0.001);
	visibility = smoothstep(0.02, 0.16, length(eye.xy) / max(length(eye), 0.001));
	float spread = 0.32 + UV.y * (0.19 + 0.15 * power);
	VERTEX.xy = vec2(0.0, 0.07) + side * UV.x * spread * size_factor;
	VERTEX.z -= UV.y * (2.6 * (1.0 - power) + 0.93 * (1.0 - size_factor));
}

void fragment() {
	float t = UV.y;
	float x = UV.x + 0.115 * sin(t * 12.0 - phase) * t;
	float ripples = sin(t * 29.0 - phase * 2.0 + x * 2.0) * sin(t * 13.0 - phase + x * 5.0);
	float edge = 1.0 - smoothstep(0.1, 1.0, abs(x));
	float fade = smoothstep(0.0, 0.07, t) * (1.0 - smoothstep(0.06, 1.0, t));
	vec3 vapor = mix(vec3(0.895, 0.759, 0.615), vec3(0.36, 0.40, 0.42), t);
	ALBEDO = OUTPUT_IS_SRGB ? vapor : pow(vapor, vec3(2.2));
	ALPHA = (0.135 + 0.082 * ripples) * power * edge * fade * visibility;
}
