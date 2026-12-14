#include "res://arena/light.gdshaderinc"

#ifdef RIPPLES
uniform sampler2D reflection : hint_screen_texture, repeat_disable, filter_linear;
uniform sampler2D depths : hint_depth_texture, repeat_disable, filter_nearest;
#endif

varying vec3 point;

void vertex() {
	point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 view = normalize(CAMERA_POSITION_WORLD - point);
	vec2 p = point.xz;
	vec4 swell = grain4(TURN * p * vec2(0.013, 0.034));
	vec4 wave = grain4(p * vec2(0.082, 0.38));
	vec2 ripple = (wave.rg - 0.5) * vec2(0.11, 0.19) + (swell.gb - 0.5) * 0.069;
	if (!simple) {
		ripple += (grain4(TURN * p * vec2(0.38, 0.97)).gb - 0.5) * 0.106;
	}
	vec3 normal = normalize(vec3(ripple.x, 1.0, ripple.y));
	vec3 reflected = reflect(-view, normal);
	float cosine = clamp(dot(reflected, sunlight), 0.0, 1.0);
	float rim = pow(1.0 - clamp(dot(view, normal), 0.0, 1.0), 2.0);
	float glint = pow(cosine, 1400.0) * 2.6 + pow(cosine, 235.0) * 0.33;
	vec3 lake = mix(vec3(0.025, 0.321, 0.376), vec3(0.146, 0.54, 0.612), rim);
	lake += vec3(0.053, 0.072, 0.065) * (wave.b + swell.a - 1.0);
	lake += vec3(0.15, 0.121, 0.082) * pow(cosine, 17.0);
	lake = mix(lake, vec3(1.0, 0.796, 0.367), min(1.0, glint * 1.28));
	lake += vec3(0.23, 0.18, 0.31) * max(0.0, glint - 0.83);
	float opacity = clamp(0.94 - 0.63 * rim + glint, 0.22, 1.0);
#ifdef RIPPLES
	// Ближние объекты перед водой не участвуют в смещении отражения.
	vec2 offset = ripple * vec2(0.038, 0.122) * smoothstep(0.0, 0.24, view.y);
	vec2 coord = SCREEN_UV + offset;
	if (textureLod(depths, coord, 0.0).r > FRAGCOORD.z) {
		coord = SCREEN_UV;
	}
	vec3 image_color = textureLod(reflection, coord, 0.0).rgb;
	ALBEDO = mix(image_color, palette(lake), opacity);
	ALPHA = 1.0;
#else
	ALBEDO = palette(lake);
	ALPHA = clamp(opacity + 0.07 + 0.18 * (wave.b - 0.5), 0.27, 1.0);
#endif
}
