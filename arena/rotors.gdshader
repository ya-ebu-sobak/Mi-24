shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never, fog_disabled;

uniform bool gold;
uniform float phase;

varying vec2 blade;

void vertex() {
	float angle = UV2.x > 0.5 ? -1.5 * phase : phase;
	float s = sin(angle);
	float c = cos(angle);
	blade = mat2(vec2(c, -s), vec2(s, c)) * UV;
}

void fragment() {
	bool small = UV2.x > 0.5;
	float radius = length(blade);
	float pixel = max(length(dFdx(blade)), length(dFdy(blade)));
	// Четыре лопасти. Рисунок и короткий след вращаются вместе.
	vec2 local = abs(blade.x) > abs(blade.y) ?
			vec2(abs(blade.x), blade.y * sign(blade.x)) :
			vec2(abs(blade.y), -blade.x * sign(blade.y));
	float width = small ? 0.068 : 0.027;
	float offset = local.y + 0.045 * local.x + 0.16 * max(0.0, local.x - 0.86);
	float d = abs(offset) - width * (1.0 - 0.32 * smoothstep(0.23, 1.0, local.x));
	float aa = clamp(0.54 * pixel, 0.001, small ? 0.12 : 0.056);
	float stroke = 1.0 - smoothstep(-aa, aa, d);
	float trail = 1.0 - smoothstep(0.0, width + local.x * (small ? 0.41 : 0.225), abs(offset + width));
	float tip = 1.0 - smoothstep(0.985 - aa, 0.985 + aa, radius);
	float center = small ? 0.142 : 0.042;
	float core = 1.0 - smoothstep(center - aa, center + aa, radius);
	vec3 accent = gold ? vec3(0.82, 0.55, 0.221) : vec3(0.136, 0.496, 0.711);
	vec3 paint = mix(vec3(0.134, 0.159, 0.17), vec3(0.302, 0.331, 0.341), smoothstep(-width, width, offset));
	paint = mix(paint, vec3(0.591, 0.613, 0.625), 1.0 - smoothstep(0.088 - aa, 0.135 + aa, local.x));
	paint = mix(paint, vec3(0.689, 0.726, 0.735), smoothstep(0.841 - aa, 0.841 + aa, local.x));
	paint = mix(paint, accent, smoothstep(0.893 - aa, 0.893 + aa, local.x));
	paint = mix(paint, vec3(0.237, 0.251, 0.264), core);
	ALBEDO = OUTPUT_IS_SRGB ? paint : pow(paint, vec3(2.2));
	ALPHA = max(tip * (0.75 * stroke + 0.156 * trail + (small ? 0.065 : 0.0)), core);
}
