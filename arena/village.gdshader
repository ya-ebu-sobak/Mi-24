shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;
#include "res://arena/light.gdshaderinc"

uniform sampler2D tree_shade : repeat_disable, filter_linear_mipmap;
varying vec3 point;
varying vec3 finish;
varying float facing;

void vertex() {
	point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 n = normalize(mat3(MODEL_MATRIX) * NORMAL);
	n.y *= sign(MODEL_MATRIX[1].y);
	facing = clamp(dot(n, sunlight), 0.0, 1.0);
	finish = UV2.x == 4.0 ? INSTANCE_CUSTOM.rgb : COLOR.rgb;
}

// Гасим мелкие полосы вдали, чтобы при движении не рябили крыши и окна.
float stripe(float x, float half_width, float px) {
	return 1.0 - smoothstep(half_width - px, half_width + px, abs(x));
}

void fragment() {
	vec3 color = finish;
	vec2 cell = point.xz + abs(point.y) * vec2(0.15, 0.69);
	vec4 grit = grain4(cell * 0.67);
	float px = max(0.001, length(fwidth(UV)) * 0.43);
	float close_up = 1.0 - smoothstep(0.42, 1.36, px);
	int kind = int(UV2.x + 0.5);
	if (kind == 1) {
		float x = abs(UV.x - UV2.y * 0.5);
		float edge = smoothstep(3.36 - px, 3.49 + px, x + 0.22 * (grit.b - 0.5));
		color = mix(color, vec3(0.79, 0.71, 0.58), edge);
		float paint = stripe(x - 3.18, 0.092, px);
		paint += stripe(x, 0.087, px) * stripe(fract(UV.y / 7.5) - 0.5, 0.21, px / 7.5);
		color = mix(color, vec3(1.0, 0.92, 0.74), paint * close_up * 0.8);
	} else if (kind == 2) {
		float windows = max(1.0, floor(UV2.y / 3.0));
		vec2 pane = vec2(fract(UV.x * windows / UV2.y), fract(UV.y / 3.14)) - vec2(0.5, 0.55);
		float frame = max(abs(pane.x) * 1.36, abs(pane.y));
		vec3 glass = mix(vec3(0.086, 0.178, 0.22), vec3(0.36, 0.49, 0.58), facing);
		color *= 1.0 - 0.21 * (1.0 - smoothstep(0.0, 0.91, UV.y));
		float opening = stripe(frame, 0.24, px * 0.26);
		glass *= 0.83 + 0.31 * smoothstep(-0.25, 0.25, pane.y);
		float trim = stripe(frame, 0.30, px * 0.3);
		color = mix(color, vec3(0.42, 0.31, 0.21), 0.48 * (1.0 - smoothstep(0.4, 0.55, UV.y)));
		vec3 recess = mix(color, vec3(0.43, 0.32, 0.25), trim * 0.73);
		color = mix(color * 0.88, mix(recess, glass, opening), close_up);
	} else if (kind == 3) {
		float ridges = stripe(fract(UV.y * 1.58) - 0.5, 0.14, px * 1.58);
		color *= 1.0 - ridges * close_up * 0.135;
	} else if (kind == 5) {
		color *= 0.86 + grit.b * 0.32;
	} else if (kind == 6) {
		vec2 cut = abs(fract(point.xz * 0.89) - 0.5);
		color *= 1.0 - 0.17 * close_up * stripe(max(cut.x, cut.y) - 0.5, 0.06, px);
	}
	float shade = 0.0;
	if (kind == 1 || kind == 6) {
		shade = texture(tree_shade, 0.5 + point.xz / 3072.0).r;
	}
	color *= 0.91 + 0.17 * grit.g;
	color *= mix(vec3(0.55, 0.62, 0.73), vec3(1.27, 1.13, 0.91), sqrt(facing) * (1.0 - shade));
	ALBEDO = palette(haze(color, point - CAMERA_POSITION_WORLD));
}
