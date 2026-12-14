shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
#include "res://arena/light.gdshaderinc"

varying vec3 point;
varying float side;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	vec2 tangent = vec2(CAMERA_POSITION_WORLD.z - root.z, root.x - CAMERA_POSITION_WORLD.x);
	tangent = length(tangent) > 0.001 ? normalize(tangent) : vec2(1.0, 0.0);
	float width = length(MODEL_MATRIX[0].xyz);
	point = root + vec3(tangent.x, 0.0, tangent.y) * width * (UV.x - 0.5);
	point.y += MODEL_MATRIX[1].y * (1.0 - UV.y);
	side = dot(tangent, sunlight.xz);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(point, 1.0);
}

void fragment() {
	float seed = COLOR.a;
	float row = UV.y;
	float x = UV.x - 0.5;
	float twig = grain4(vec2(seed * 153.0 + x * 11.0, row * 54.0)).r;
	x += (twig - 0.5) * row * 0.075;
	float branch = fract(row * (6.0 + seed * 4.0) + seed * 3.0 + 0.31 * abs(x));
	float width = min(1.0, row * 1.48) * (0.21 + branch * 0.216 + twig * 0.088);
	width *= 1.0 - smoothstep(0.82, 0.96, row);
	if (abs(x) > max(width, 0.028)) {
		discard;
	}
	float light = max(0.0, x * side * 1.4 + 0.25 - 0.39 * row);
	vec3 color = COLOR.rgb * (1.18 - row * 0.67 + branch * 0.13 + twig * 0.23);
	color += vec3(0.32, 0.26, 0.082) * light;
	if (row > 0.92) {
		color = vec3(0.16, 0.115, 0.078);
	}
	ALBEDO = palette(haze(color, point - CAMERA_POSITION_WORLD));
}
