shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never;
#include "res://arena/light.gdshaderinc"

uniform float speed;
uniform float length_m;
varying vec3 point;
varying vec2 local;

void vertex() {
	point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	local = VERTEX.xz + vec2(0.0, 38.0);
}

void fragment() {
	vec4 foam = grain4(point.xz * 0.65);
	vec4 surge = grain4(local * vec2(0.48, 0.25));
	float x = abs(local.x);
	float tail = local.y;
	float crest = 4.2 + 0.29 * tail + (foam.r - 0.5) * 1.25 + (surge.b - 0.5) * 1.85;
	float rim = 1.0 - smoothstep(0.23, 1.6 + tail * 0.043, abs(x - crest));
	float band = 1.0 - smoothstep(1.0, 5.0 + tail * 0.075, x);
	float froth = rim + band * smoothstep(6.0, 14.0, tail) * (0.74 + foam.g * 0.37);
	float vanish = 1.0 - smoothstep(0.15, 1.0, tail / length_m);
	ALBEDO = palette(haze(vec3(0.81, 0.98, 0.94), point - CAMERA_POSITION_WORLD));
	ALPHA = speed * vanish * smoothstep(0.0, 5.5, tail) * froth * (0.19 + foam.b * 0.7);
}
