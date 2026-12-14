shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;
#include "res://arena/light.gdshaderinc"

uniform sampler2D tree_shade : repeat_disable, filter_linear_mipmap;
varying vec3 point;
varying vec3 slope;

void vertex() {
	point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	slope = NORMAL;
}

void fragment() {
	vec3 n = normalize(slope);
	float h = abs(point.y);
	vec2 coord = point.xz + vec2(0.32, -0.31) * h;
	vec4 broad = smooth_grain(coord * 0.0089);
	vec4 medium = grain4(TURN * coord * 0.042);
	vec4 leaf = grain4(coord * 0.19);
	// Привязка к рельефу не даёт мелким бликам мерцать при повороте камеры.
	vec2 bump = (broad.ba - 0.5) * 0.26 + (medium.rg - 0.5) * 0.172;
	if (!simple) {
		bump += (leaf.rg - 0.5) * 0.091;
	}
	n = normalize(n + vec3(bump.x, 0.0, bump.y));
	float texture_v = dot(vec3(broad.g, medium.r, leaf.a) - 0.5, vec3(0.39, 0.31, 0.24));
	if (!simple) {
		texture_v += 0.16 * (grain4(TURN * coord * 0.62).b - 0.5);
	}
	float sun = smoothstep(-0.043, 0.77, dot(n, sunlight) + texture_v * 0.23);
	float ridge = smoothstep(360.0, 1450.0, h + (broad.r - 0.5) * 370.0);
	float stone = smoothstep(0.20, 0.45, 1.0 - n.y + texture_v * 0.25 + ridge * 0.166);
	vec3 pine = mix(vec3(0.027, 0.157, 0.195), vec3(0.204, 0.412, 0.232), sun);
	vec3 moss = mix(vec3(0.10, 0.302, 0.289), vec3(0.631, 0.645, 0.334), sun);
	vec3 green = mix(pine, moss, smoothstep(0.45, 0.83, broad.r + texture_v));
	vec3 rock = mix(vec3(0.108, 0.197, 0.293), vec3(0.782, 0.616, 0.443), sun);
	vec3 color = mix(green, rock, stone);
	float snow = smoothstep(1670.0, 2120.0, h + (n.y - 0.67) * 1350.0 + texture_v * 750.0);
	color = mix(color, mix(vec3(0.601, 0.729, 0.84), vec3(1.0, 0.904, 0.72), sun), snow);
	vec3 beach = mix(vec3(0.552, 0.478, 0.341), vec3(0.99, 0.867, 0.618), sun);
	beach = mix(rock, beach, smoothstep(0.53, 0.88, n.y));
	color = mix(beach, color, smoothstep(0.85, 4.65, h + texture_v * 2.5));
	color *= 0.91 + texture_v * 0.61 + 0.14 * broad.a;
	if (h < 60.0) {
		float shadow = texture(tree_shade, 0.5 + point.xz / 3072.0).r;
		color *= 1.0 - vec3(0.51, 0.38, 0.27) * shadow;
	}
	ALBEDO = palette(haze(color, point - CAMERA_POSITION_WORLD));
}
