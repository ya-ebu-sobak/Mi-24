shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never;
#include "res://arena/light.gdshaderinc"

varying vec3 point;

void vertex() {
	point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec4 sample_a = grain4(point.xz * 0.045);
	float depth = UV.x + 0.16 * (sample_a.r - 0.5) + 0.083 * (grain4(point.xz * 0.27).b - 0.5);
	float foam = 1.0 - smoothstep(0.0, 0.10, depth);
	vec3 color = mix(vec3(0.114, 0.62, 0.579), vec3(0.406, 0.784, 0.672), 1.0 - smoothstep(0.12, 0.63, depth));
	color = mix(color, vec3(0.94, 0.985, 0.836), foam);
	ALBEDO = palette(haze(color, point - CAMERA_POSITION_WORLD));
	ALPHA = (0.654 + 0.18 * sample_a.a) * (1.0 - smoothstep(0.01, 1.0, depth));
}
