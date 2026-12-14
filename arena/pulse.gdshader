shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, fog_disabled, shadows_disabled;

uniform vec4 tint : source_color;
uniform float strength;

void fragment() {
	float eye = clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
	float edge = 1.0 - smoothstep(0.0, 0.34, eye);
	float crest = 1.0 - smoothstep(0.0, 0.15 + fwidth(eye), eye);
	ALBEDO = mix(tint.rgb, vec3(0.92, 0.96, 1.0), crest * 0.8);
	ALPHA = strength * (0.065 * edge + 0.38 * crest);
}
