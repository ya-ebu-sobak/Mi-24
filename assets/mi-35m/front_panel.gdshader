shader_type spatial;
render_mode cull_disabled, unshaded, depth_draw_never, shadows_disabled;

uniform sampler2D flight : filter_linear, repeat_disable;
uniform bool show_flight = false;
uniform sampler2D right_flight : filter_linear, repeat_disable;
uniform bool show_right = false;
uniform sampler2D finish : source_color, filter_linear, repeat_disable;
uniform vec3 graphite : source_color = vec3(0.215, 0.286, 0.325);
uniform vec3 worn : source_color = vec3(0.50, 0.46, 0.41);
#include "lining.gdshaderinc"
varying vec3 eye;
varying vec3 local_pos;
varying vec3 local_normal;

void vertex() {
	local_pos = VERTEX;
	eye = (CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz) * mat3(MODEL_MATRIX);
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
	vec3 glass = p - vec3(0.418, -0.028, 3.628);
	vec3 mirror_normal = vec3(-0.8055, 0.0, -0.5926);
	bool mirror = abs(dot(glass, mirror_normal)) < 0.0018 && dot(local_normal, mirror_normal) > 0.985
		&& abs(glass.x) < 0.046 && abs(glass.y) < 0.057;
	bool rail = p.z > 2.89 && p.z < 3.872 && p.x > 0.342 && p.x < 0.516
		&& p.y > -0.192 && p.y < 0.077 && !panel && !wall;
	bool sill = p.x < -0.427 && p.x > -0.719 && p.y > -0.666 && p.y < -0.42
		&& p.z > 2.892 && p.z < 3.783 && !armrest && !cushion && !side;
	bool brow = abs(p.x) < 0.462 && p.z > 3.725 && p.z < 3.979 && p.y < 0.069
		&& p.y > -0.293 && !panel && !hood && !screens && abs(p.x) > 0.135;
	bool trim = p.x > 0.307 && p.x < 0.386 && p.y < -0.529 && p.y > -0.875 && p.z < 3.639 && p.z > 3.0;
	if (!(trim || mirror || rail || sill || brow || panel || screens || hood || side || left_panel || wall || floor_plate || footwell || cushion || armrest)) {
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
	uv /= vec2(1.28, 0.6);
	vec3 paint = texture(finish, uv).rgb;
	float grain = fract(52.982 * fract(dot(floor(p.xy * 2400.0), vec2(0.06711, 0.00584))));
	// Однотонные накладки следуют геометрии модели. Кнопки добавляет bezels.gd.
	if (wall) {
		paint = graphite * (0.49 + 0.56 * smoothstep(-0.87, -0.12, p.y));
		grain = fract(dot(floor(p.yz * 2100.0), vec2(0.7549, 0.5698)));
	}
	// Стенка за новой скошенной панелью.
	if (left_panel) {
		paint = graphite * (0.38 + 0.22 * smoothstep(-0.8, -0.32, p.y));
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
	// Мягкая тень у кожуха и у нижнего края. На работающие экраны её не наносим.
	if (panel || side || wall) {
		float lip = smoothstep(0.10, 0.22, abs(p.x)) + smoothstep(0.0, 0.15, -p.y);
		float light = side ? 0.93 : 0.69 + 0.31 * clamp(lip, 0.0, 1.0);
		vec2 cell = floor(vec2(wall ? p.z : p.x, p.y) * 590.0);
		float grain2 = fract(52.982 * fract(dot(cell, vec2(0.06711, 0.00584))));
		paint *= light * (0.975 + 0.05 * grain2);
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
		paint = graphite * (0.37 + 0.36 * n.z + 0.66 * n.y);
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
	if (trim) {
		vec3 light = vec3(-0.54, 0.8, -0.25);
		float amount = max(0.0, dot(local_normal, light));
		paint = mix(seal * 0.66, graphite, 0.16 + amount * 0.49);
		if (p.y > -0.624) {
			paint = mix(paint, steel * 0.63, amount * amount);
		}
	}
	if (wall && p.z > 3.558 && p.z < 3.731 && p.y < -0.252 && p.y > -0.48) {
		vec2 q = vec2(p.z - 3.645, p.y + 0.364);
		vec2 span = vec2(0.052, 0.067);
		float t = smoothstep(0.0, 0.016, min(0.080 - abs(q.x), 0.1 - abs(q.y)));
		paint = mix(paint, inset(q, span), t);
	}
	if (wall && p.z > 3.423 && p.z < 3.579 && p.y < -0.201 && p.y > -0.301) {
		vec2 q = abs(vec2(p.z - 3.495, p.y + 0.254));
		vec2 d = q - vec2(0.063, 0.028);
		float border = max(d.x, d.y);
		paint *= 0.42 + 0.58 * smoothstep(0.0005, 0.002, abs(border));
		if (border < 0.0) {
			paint *= 0.84;
			if (q.x < 0.042 && q.y < 0.015) {
				paint *= 0.29 + 0.69 * smoothstep(0.0, 0.002, abs(mod(p.z, 0.007) - 0.0035));
			}
			paint = fastener(paint, q - vec2(0.053, 0.018));
		}
	}
	if (brow) {
		paint = mix(seal * 0.77, graphite, 0.22 + n.y * 0.68);
	}
	if (rail) {
		float h = p.y + 0.081 + 0.308 * (p.z - 3.55);
		paint = mix(seal, graphite, 0.25 + 0.53 * n.y);
		if (p.z > 3.36 && p.z < 3.738 && n.x > 0.72 && n.z < 0.43) {
			paint = sill_finish(p, n, h);
		}
	}
	if (sill) {
		paint = mix(seal, graphite, 0.34 + 0.55 * n.y);
		if (p.x < -0.538 && n.y > 0.90) {
			vec2 uv_sill = vec2(p.x + 0.586, mod(p.z, 0.12) - 0.06);
			paint *= 0.39 + 0.65 * smoothstep(0.0004, 0.0026, abs(abs(uv_sill.x) - 0.024));
			paint = fastener(paint, uv_sill);
		}
	}
	if (mirror) {
		vec3 axis = vec3(0.5926, 0.0, -0.8055);
		vec3 v = normalize(eye - p);
		paint = mirror_finish(vec2(dot(glass, axis), glass.y), vec2(dot(v, axis), v.y - 0.38));
		grain = 0.5;
	}
	ALBEDO = paint * (0.97 + 0.06 * grain);
}
