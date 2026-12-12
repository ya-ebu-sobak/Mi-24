shader_type spatial;
render_mode cull_disabled, unshaded, depth_draw_never, shadows_disabled;

uniform sampler2D finish : source_color, filter_linear, repeat_disable;
uniform vec3 graphite : source_color = vec3(0.18, 0.185, 0.19);
uniform vec3 worn : source_color = vec3(0.50, 0.46, 0.41);
varying vec3 local_pos;
varying vec3 local_normal;

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
}

void fragment() {
	// Координаты в исходной модели. Боковые стенки и стекло не перекрашиваем.
	vec3 p = local_pos;
	float depth = p.z - 0.176 * p.y;
	bool panel = abs(depth - 3.917) < 0.016 && p.x > -0.397 && p.x < 0.426
		&& p.y > -0.51 && p.y < 0.018 && p.z > 3.82;
	bool screens = p.y < -0.147 && p.y > -0.378 && p.x > -0.396 && p.x < 0.165
		&& depth > 3.863 && depth < 3.92;
	bool hood = p.z > 3.69 && p.z < 3.88 && p.y > -0.1 && p.y < 0.085 && abs(p.x - 0.027) < 0.14;
	if (!(panel || screens || hood)) {
		discard;
	}
	// Рисунок привязан к панели, а не к камере.
	vec2 uv = (vec2(0.45, 0.08) - p.xy) / vec2(0.9, 0.6);
	vec3 paint = texture(finish, uv).rgb;
	float grain = fract(52.982 * fract(dot(floor(p.xy * 2400.0), vec2(0.06711, 0.00584))));
	// Фаски и задняя стенка за рамками остаются тёмными.
	bool frame = p.y < -0.14 && p.y > -0.385 && p.x < 0.17;
	if (frame && (!screens || abs(local_normal.z) < 0.7)) {
		paint = graphite * 0.74;
	}
	if (hood) {
		vec3 n = abs(local_normal);
		paint = graphite * (0.42 + 0.5 * n.z + 0.82 * n.y);
		// Узкая потёртость на верхней кромке кожуха.
		float edge = 1.0 - smoothstep(0.0, 0.0012, abs(p.y - 0.0565));
		paint = mix(paint, worn, edge * smoothstep(0.3, 0.8, grain));
	}
	ALBEDO = paint * (0.97 + 0.06 * grain);
}
