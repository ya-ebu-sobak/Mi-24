shader_type spatial;
render_mode cull_disabled, unshaded, depth_draw_never, shadows_disabled;

uniform sampler2D flight : filter_linear, repeat_disable;
uniform bool show_flight = false;
uniform sampler2D right_flight : filter_linear, repeat_disable;
uniform bool show_right = false;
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
	// Координаты в исходной модели. Стекло не перекрашиваем.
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
	vec3 n = abs(local_normal);
	bool wall = abs(p.x - 0.488) < 0.003 && p.y < -0.09 && p.y > -0.876
		&& p.z > 2.891 && p.z < 3.85;
	bool floor_plate = abs(p.y + 0.87533) < 0.0005 && n.y > 0.99
		&& p.z > 2.891 && p.z < 4.101 && abs(p.x) < 0.57;
	bool footwell = p.y < -0.511 && p.y > -0.875 && p.z < 4.104 && (
		(abs(p.x) < 0.123 && p.z > 3.768) ||
		(abs(p.x) > 0.245 && abs(p.x) < 0.313 && p.z > 3.677 && n.x > 0.87));
	bool cushion = p.x < -0.325 && p.x > -0.5 && p.z > 3.321 && p.z < 3.551
		&& p.y > -0.622 && p.y < -0.606;
	bool armrest = abs(p.y + 0.6503 + 0.098 * p.x) < 0.009
		&& p.x < -0.302 && p.x > -0.615 && p.z > 2.89 && p.z < 3.307;
	// Не переносим рисунок на торец центрального щитка и боковые грани рукояток.
	bool left_panel = p.x > 0.255 && p.x < 0.491 && p.y < -0.28 && p.y > -0.876
		&& gap > -0.016 && gap < 0.017 && !wall
		&& abs(dot(local_normal, vec3(0.47, -0.486, 0.737))) > 0.97 && n.z < 0.9;
	if (!(panel || screens || hood || side || left_panel || wall || floor_plate || footwell || cushion || armrest)) {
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
	uv /= vec2(1.472, 0.6);
	vec3 paint = texture(finish, uv).rgb;
	float grain = fract(52.982 * fract(dot(floor(p.xy * 2400.0), vec2(0.06711, 0.00584))));
	// Однотонные накладки следуют геометрии модели. Кнопки добавляет bezels.gd.
	if (wall) {
		paint = graphite * 0.60;
		grain = fract(dot(floor(p.yz * 2100.0), vec2(0.7549, 0.5698)));
	}
	if (left_panel && p.y < -0.594) {
		paint = graphite * 0.58;
	}
	if (left_panel && p.y > -0.44 && p.y < -0.39 && gap < -0.005) {
		// Центры верхних граней двух восьмигранных ручек в исходной сетке.
		vec3 d = p - (p.x > 0.41 ? vec3(0.43015, -0.41265, 3.79553)
			: vec3(0.38954, -0.41816, 3.81846));
		if (length(d) < 0.02) {
			float stripe = abs(d.x + (p.x > 0.41 ? -0.18 : 0.42) * d.y);
			paint = mix(graphite * 2.0, graphite * 0.42, smoothstep(0.011, 0.016, length(d)));
			if (d.y > -0.002 && stripe < 0.0014) {
				paint = vec3(0.73, 0.68, 0.57);
			}
		}
	}
	if (floor_plate) {
		vec2 mat = abs(vec2(abs(p.x) - 0.126, p.z - 3.82));
		paint = graphite * 0.54;
		if (mat.x < 0.096 && mat.y < 0.219) {
			paint *= (mat.x < 0.091 && mat.y < 0.214)
				? 0.45 + 0.48 * smoothstep(0.001, 0.003, abs(mod(p.z, 0.012) - 0.006)) : 1.35;
		}
	}
	if (footwell) {
		paint = graphite * (0.44 + n.z * 0.47);
		if (n.z > 0.91 && abs(p.x) < 0.12) {
			vec2 d = abs(p.xy - vec2(0.001, -0.602));
			float rim = max(d.x - 0.094, d.y - 0.057);
			paint *= 0.68 + 0.56 * smoothstep(0.0005, 0.003, abs(rim));
			if (distance(d, vec2(0.082, 0.045)) < 0.004) {
				paint *= 2.4;
			}
			if (d.x < 0.06 && d.y < 0.027) {
				paint *= 0.3 + 0.55 * smoothstep(0.001, 0.003, abs(mod(p.y, 0.009) - 0.0045));
			}
		}
	}
	if (cushion) {
		vec2 d = abs(p.xz - vec2(-0.4125, 3.404));
		float edge = max(d.x - 0.071, d.y - 0.066);
		paint = graphite * (0.4 + 0.44 * n.y);
		if (abs(edge) < 0.001 && mod(p.x + p.z, 0.006) < 0.004) {
			paint *= 1.85;
		}
	}
	if (armrest) {
		float height = p.y + 0.6503 + 0.098 * p.x;
		paint = graphite * (n.y < 0.95 ? 0.44 : (height > 0.002 ? 1.28 : 0.78));
		vec2 d = abs(p.xz - vec2(-0.38, 3.17));
		if (d.x < 0.049 && d.y < 0.060) {
			paint *= d.x < 0.045 && d.y < 0.055
				? 0.38 + 0.62 * smoothstep(0.002, 0.004, abs(mod(p.z, 0.009) - 0.0045)) : 1.6;
		}
		if (p.z > 3.252 && height > 0.002) {
			float dx = mod(p.x + 0.061, 0.08) - 0.04;
			paint *= abs(dx) < 0.002 && p.z > 3.278 ? 12.0 : 0.59;
		}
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
		} else if (show_right && depth < 3.907) {
			vec2 uv_right = (vec2(-0.147, -0.179) - p.xy) / vec2(0.220, 0.168);
			if (all(greaterThanEqual(uv_right, vec2(0.0))) && all(lessThanEqual(uv_right, vec2(1.0)))) {
				paint = texture(right_flight, uv_right).rgb;
			}
		}
	}
	if (hood) {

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
	// Тёмная ниша между центральным щитком и наклонной консолью.
	if (left_panel) {
		float seam = p.x - 0.31948 - (p.y + 0.47269) * (p.y > -0.47269 ? 0.681 : 0.153);
		paint *= mix(1.0, 0.085, smoothstep(-0.563, -0.54, p.y) * (1.0 - smoothstep(0.0, 0.005, seam)));
	}
	ALBEDO = paint * (0.97 + 0.06 * grain);
}
