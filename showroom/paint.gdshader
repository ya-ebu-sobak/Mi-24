shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D paint : filter_linear_mipmap, repeat_disable;
uniform bool tandem;
uniform sampler2D surface_map : filter_linear_mipmap, repeat_disable;
uniform bool use_surface_map = false;

const vec3 LUMA = vec3(0.25, 0.60, 0.15);

// Для крупного плана интерполируем цвет теми же шестнадцатью отсчётами.
// Крайние веса задают наклон линии при переходе между центрами текселей.
vec4 curve_weights(float t) {
	float a = -0.5 * t * (1.0 - t) * (1.0 - t);
	float b = 1.0 - t * t * (2.5 - 1.5 * t);
	float d = -0.5 * t * t * (1.0 - t);
	return vec4(a, b, 1.0 - a - b - d, d);
}

// На сильном увеличении сужаем полутон, оставляя границы штриха
// и середину перехода на прежнем месте.
float coverage_at_zoom(float x, float pixel) {
	return mix(x, smoothstep(0.0, 1.0, x), 1.0 - smoothstep(0.12, 0.36, pixel));
}

// По 4×4 текселям оцениваем цвет, центр и направление светлого мазка.
// Чем шире пятно, тем меньше влияние фильтра. Считаем в исходной гамме.
vec3 pigment(vec2 uv, float pixel, inout vec3 original) {
	vec2 p = uv * vec2(textureSize(paint, 0)) - 0.5;
	vec2 f = fract(p);
	ivec2 cell = ivec2(floor(p));
	// Фоновый тон и диапазон светлой краски у двух исходников различны.
	float bg = tandem ? 0.159 : 0.155;
	float width = tandem ? 0.123 : 0.34;
	float mass = 0.0;
	vec2 mean = vec2(0.0);
	vec3 moments = vec3(0.0);
	vec3 dye = vec3(0.0);
	float peak = 0.0;
	vec4 wx = curve_weights(f.x);
	vec4 wy = curve_weights(f.y);
	vec3 contour = vec3(0.0);
	vec3 dark = original;
	vec3 bright = original;
	vec3 pool = vec3(0.0);
	float area = 0.0;
	for (int i = -1; i <= 2; ++i) {
		for (int j = -1; j <= 2; ++j) {
			ivec2 k = ivec2(i, j);
			vec2 v = vec2(k) - f;
			vec3 color = texelFetch(paint, cell + k, 0).rgb;
			contour += color * wx[i + 1] * wy[j + 1];
			if (i >= 0 && i <= 1 && j >= 0 && j <= 1) {
				dark = min(dark, color);
				bright = max(bright, color);
			}
			float l = dot(color, LUMA);
			float mark = smoothstep(0.04, 0.97, (l - bg) / width);
			float gauss = exp(-0.92 * dot(v, v)) * (1.0 - smoothstep(1.45, 2.0, max(abs(v.x), abs(v.y))));
			if (!tandem) {
				vec3 delta = color - original;
				float d = dot(delta, delta) * 34.0;
				float cover = gauss / (1.0 + d * d);
				pool += color * cover;
				area += cover;
			}
			float weight = gauss * mark;
			peak = max(peak, weight);
			mass += weight;
			mean += v * weight;
			moments += v.xxy * v.xyy * weight;
			dye += color * weight;
		}
	}
	float norm = 1.0 / max(mass, 0.0001);
	mean *= norm;
	vec3 cov = moments * norm - mean.xxy * mean.xyy;
	float gap = length(vec2(cov.x - cov.z, 2.0 * cov.y));
	float minor = 0.5 * (cov.x + cov.z - gap);
	float major = minor + gap;
	float confidence = smoothstep(0.083, 0.29, gap) * smoothstep(0.13, 0.33, major);
	// Меньшая ось ковариации идёт поперёк штриха. У круглого пятна
	// надёжного направления нет, учитываем обе координаты.
	vec2 direction = normalize(abs(cov.x - minor) > abs(cov.z - minor) ?
			vec2(-cov.y, cov.x - minor + 0.00001) : vec2(cov.z - minor + 0.00001, -cov.y));
	float offset = mix(length(mean), abs(dot(direction, mean)), confidence);
	float dist = offset / max(1.0 - 1.53 * minor, 0.45);
	float wide = 0.162 + 0.29 * smoothstep(0.03, 0.42, minor);
	float aa = clamp(pixel * 0.51, 0.095, 0.42);
	float line = coverage_at_zoom(1.0 - smoothstep(wide - aa, wide + aa, dist), pixel);
	float strong = smoothstep(0.09, 1.0, mass);
	float coverage = smoothstep(0.022, 0.32, peak);
	vec3 color = dye * norm;
	float l = dot(color, LUMA);
	float strength = smoothstep(0.02, 0.96, (l - bg) / width);
	float fade = 1.0 - smoothstep(0.18, 0.42, minor);
	// На широких цветных пятнах JPEG сглаживаем блоки сжатия.
	// У соседей по другую сторону цветовой границы вес ниже.
	if (!tandem) {
		contour = mix(contour, pool / max(0.00001, area), 0.86 * smoothstep(0.13, 0.31, minor));
	}
	// Ограничиваем интерполяцию четырьмя ближайшими цветами, чтобы не возникал ореол.
	original = clamp(contour, dark, bright);
	vec3 ink = max(original * (1.0 - strong * fade * 0.33), vec3(0.103, 0.108, 0.115));
	vec3 fine = color + vec3(tandem ? 0.24 : 0.165) * strength;
	return mix(ink, fine, (0.46 + 0.54 * confidence) * line * strong * fade * coverage);
}

float value(vec2 coord) {
	return dot(textureLod(paint, coord, 0.0).rgb, LUMA);
}

// На границе мазка оцениваем покрытие в центрах четвертей пикселя.
// Смещения берём из исходной развёртки, без новых чтений текстуры.
// Сплошная краска и фон остаются без изменений.
float edge_coverage(float offset, float pixel, vec2 slope_px) {
	float aa = clamp(pixel * 0.39, 0.061, 0.30);
	float stroke = 1.0 - smoothstep(0.115 - aa, 0.115 + aa, abs(offset));
	float edge = smoothstep(0.0, 0.10, min(stroke, 1.0 - stroke));
	float weight = edge * (1.0 - smoothstep(0.22, 0.49, length(slope_px))) * (1.0 - smoothstep(0.24, 0.42, pixel));
	vec2 step_uv = vec2(slope_px.x + slope_px.y, slope_px.x - slope_px.y) * 0.25;
	vec4 d = abs(vec4(offset) + vec4(step_uv, -step_uv));
	float half_pixel = 0.5 * pixel;
	float w = clamp(half_pixel * 0.39, 0.061, 0.30);
	vec4 samples = 1.0 - smoothstep(vec4(0.115 - w), vec4(0.115 + w), d);
	samples = mix(samples, smoothstep(vec4(0.0), vec4(1.0), samples), 1.0 - smoothstep(0.12, 0.36, half_pixel));
	return mix(coverage_at_zoom(stroke, pixel), dot(samples, vec4(0.25)), 0.80 * weight);
}

// На круг приходится 11–33 текселя. У края уточняем положение только тех
// штрихов, у которых на исходном рисунке виден поперечный максимум.
vec3 printed(vec3 dye, vec2 uv, vec2 xy, vec2 unit, float radius, float r, float pixel, vec2 dx, vec2 dy) {
	vec2 axis = (tandem ? vec2(xy.y, -xy.x) : xy) / r;
	vec2 sample_at = uv + axis * unit * radius * ((0.69 - r) * 0.70);
	vec2 along = axis * unit * radius * 0.106;
	vec2 side = vec2(-axis.y, axis.x) * unit * 0.90;
	float peak = value(sample_at + along) + value(sample_at - along) + value(sample_at) * 1.5;
	float left = value(sample_at - side + along) + value(sample_at - side - along) + value(sample_at - side) * 1.5;
	float right = value(sample_at + side + along) + value(sample_at + side - along) + value(sample_at + side) * 1.5;
	float slope = 2.0 * peak - left - right;
	float height = smoothstep(tandem ? 0.02 : 0.20, tandem ? 0.20 : 1.03, slope);
	float offset = (right - left) * 0.5 / max(slope, 0.02);
	float luma = dot(dye, LUMA);
	float region = smoothstep(0.465, 0.63, r) * (1.0 - smoothstep(0.85, 0.94, r));
	float valid = smoothstep(tandem ? 0.157 : 0.115, tandem ? 0.213 : 0.30, luma);
	// Смотрим, какую часть штриха покрывает пиксель поперёк луча.
	vec2 tangent = vec2(-axis.y, axis.x);
	float span = mix(1.0, 0.69 / r, 0.70);
	float factor = mix(0.91, 0.70, smoothstep(0.21, 0.38, pixel));
	vec2 gradient = vec2(dot(dx, tangent), dot(dy, tangent)) * (span * factor);
	float line = edge_coverage(offset, pixel, gradient) * height * region * valid;
	float protect = smoothstep(0.47, 0.66, r);
	vec3 ink = pigment(uv, pixel, dye);
	ink = mix(ink, dye, protect * (tandem ? 0.7 : 0.65));
	ink = max(vec3(0.092, 0.103, 0.112), ink - vec3(0.018));
	return mix(ink, vec3(0.82, 0.835, 0.82), line * (tandem ? 0.735 : 0.526));
}

void fragment() {
	vec3 dye = texture(paint, UV).rgb;
	if (UV2.y > 1.5) {
		vec2 xy = UV2 - vec2(0.0, 4.0);
		// При повороте камеры без смещения глаза блик на стекле
		// остаётся на месте. Направление берём в мировых координатах.
		vec3 ray = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
		float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
		float shade = smoothstep(0.83, 1.0, max(abs(xy.x), abs(xy.y)));
		// Рассеянный свет от открытого неба гаснет у рамки.
		float horizon = ray.y + ray.x * (0.70 * ray.x + 0.17);
		float sky = smoothstep(-0.174, -0.135, horizon);
		float gloss = sky * (1.0 - smoothstep(-0.14, 0.25, horizon));
		dye += vec3(0.28, 0.36, 0.433) * (0.08 + 0.11 * sky + 0.27 * fresnel);
		dye *= 1.0 - 0.48 * shade;
		vec3 sheen = vec3(0.017, 0.025, 0.033) * gloss * (1.0 - 0.72 * shade);
		EMISSION = OUTPUT_IS_SRGB ? sqrt(sheen) * 0.81 : sheen;
		ROUGHNESS = 0.19 + 0.10 * shade;
		SPECULAR = 0.32;
	} else {
		vec2 unit = 1.0 / vec2(textureSize(paint, 0));
		vec2 dx = dFdx(UV) / unit;
		vec2 dy = dFdy(UV) / unit;
		vec2 delta = abs(dx) + abs(dy);
		float pixel = max(delta.x, delta.y);
		float radius = length(dx) / max(length(dFdx(UV2)), 0.00001);
		float r = max(length(UV2), 0.0001);
		float rim = smoothstep(0.82, 1.0, r);
		if (pixel < 1.0) {
			vec3 ink = printed(dye, UV, UV2, unit, radius, r, pixel, dx, dy);
			dye = mix(dye, ink, 1.0 - smoothstep(0.38, 1.0, pixel));
		}

		// За стеклом тень от кромки. Положение блика меняется
		// при повороте камеры, потёртости остаются на исходных UV.
		vec3 reflected = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
		float sky = smoothstep(0.04, 0.19, reflected.y + 0.26 * reflected.x);
		float incidence = pow(1.0 - clamp(dot(VIEW, NORMAL), 0.0, 1.0), 3.0);
		dye *= 1.0 - rim * 0.41;
		dye += vec3(0.26, 0.35, 0.46) * (0.068 + 0.17 * sky + 0.27 * incidence);
		ROUGHNESS = 0.15 + rim * 0.20;
		SPECULAR = 0.29;
	}
	if (use_surface_map) {
		// Под прозрачным слоем сохраняем шероховатость и металличность из GLB.
		vec2 surface = texture(surface_map, UV).gb;
		CLEARCOAT = SPECULAR;
		CLEARCOAT_ROUGHNESS = ROUGHNESS;
		ROUGHNESS = surface.x;
		METALLIC = surface.y;
		SPECULAR = 0.5;
	}
	ALBEDO = OUTPUT_IS_SRGB ? dye : pow(dye, vec3(2.2));
}
