shader_type spatial;
render_mode cull_disabled, unshaded, depth_draw_never, shadows_disabled;

uniform sampler2D flight : filter_linear, repeat_disable;
uniform bool show_flight = false;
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
	// Наклонная плоскость правой консоли и выступающие над ней приборы.
	float offset = 4.1444 + dot(p.xy, vec2(0.381, 0.417)) - p.z;
	bool side = p.x < -0.23 && p.x > -0.58 && p.y < -0.35 && p.y > -0.83
		&& offset > -0.001 && offset < 0.011
		&& abs(dot(local_normal, vec3(0.332, 0.363, -0.871))) > 0.93;
	// Левая панель наклонена сильнее, ниже стыка наклон меняется.
	float gap = p.z + 0.637 * p.x - 4.349 - 0.659 * p.y;
	gap += min(0.0, p.y + 0.527) * 0.24;
	bool wall = abs(p.x - 0.486) < 0.008 && abs(local_normal.x) > 0.92
		&& p.y < -0.27 && p.y > -0.78 && p.z > 3.25 && p.z < 3.84;
	bool left_panel = p.x > 0.255 && p.x < 0.491 && p.y < -0.28 && p.y > -0.876
		&& gap > -0.016 && gap < 0.017
		&& abs(dot(local_normal, vec3(0.47, -0.486, 0.737))) > 0.90;
	if (!(panel || screens || hood || side || left_panel || wall)) {
		discard;
	}
	// Рисунок привязан к панели, а не к камере.
	vec2 uv = vec2(0.45, 0.08) - p.xy;
	if (side) {
		// Оси рисунка вдоль верхней и боковой кромок консоли.
		vec3 delta = p - vec3(-0.29075, -0.49649, 3.82661);
		uv = vec2(0.95, 0.18) + vec2(dot(delta, vec3(-0.9345, 0.0, -0.356)),
			dot(delta, vec3(0.129, -0.932, -0.332)));
	}
	if (left_panel) {
		uv = vec2(1.286, 0.015) + (vec2(0.4902, -0.28261) - p.xy) * vec2(1.16, 1.2) * 0.75;
	}
	if (wall) {
		uv = vec2(1.29, 0.336) + mod(vec2(p.z, -p.y), vec2(0.15, 0.11));
	}
	uv /= vec2(1.472, 0.6);
	vec3 paint = texture(finish, uv).rgb;
	float grain = fract(52.982 * fract(dot(floor(p.xy * 2400.0), vec2(0.06711, 0.00584))));
	if (wall && abs(p.x - 0.48591) > 0.001) {
		paint = graphite * 0.72;
	}
	// Фаски и задняя стенка за рамками остаются тёмными.
	bool frame = p.y < -0.14 && p.y > -0.385 && p.x < 0.17;
	if (!side && !left_panel && !wall && frame && (!screens || abs(local_normal.z) < 0.7)) {
		paint = graphite * 0.74;
	}
	if (show_flight && screens && abs(local_normal.z) > 0.7) {
		vec2 screen_uv = (vec2(0.136, -0.178) - p.xy) / vec2(0.224, 0.17);
		if (all(greaterThanEqual(screen_uv, vec2(0.0))) && all(lessThanEqual(screen_uv, vec2(1.0)))) {
			paint = texture(flight, screen_uv).rgb;
		}
	}
	if (hood) {
		vec3 n = abs(local_normal);
		paint = graphite * (0.42 + 0.5 * n.z + 0.82 * n.y);
		// Тёмная вставка с рёбрами и крепежом на передней грани кожуха.
		if (n.z > 0.85 && p.z < 3.75) {
			vec2 d = abs(p.xy - vec2(0.0075, 0.036));
			float border = max(d.x - 0.035, d.y - 0.016);
			float bevel = 1.0 - smoothstep(0.0, 0.0015, abs(border));
			paint *= 1.0 + 0.65 * bevel;
			if (border < 0.0) {
				paint *= 0.56;
				if (d.x < 0.021 && d.y < 0.010) {
					paint *= 0.45 + 0.55 * smoothstep(0.0006, 0.002, abs(mod(d.y + 0.003, 0.006) - 0.003));
				}
				float stud = distance(d, vec2(0.029, 0.011));
				paint = mix(graphite * 1.6, paint, smoothstep(0.002, 0.003, stud));
			}
		}
		// Узкая потёртость на верхней кромке кожуха.
		float edge = 1.0 - smoothstep(0.0, 0.0012, abs(p.y - 0.0565));
		paint = mix(paint, worn, edge * smoothstep(0.3, 0.8, grain));
	}
	ALBEDO = paint * (0.97 + 0.06 * grain);
}
