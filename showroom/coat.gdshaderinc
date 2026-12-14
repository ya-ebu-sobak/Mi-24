uniform sampler2D dye : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D mesh_normal : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D surface : filter_linear_mipmap_anisotropic;
uniform float relief;

// Интерполяция для сильно увеличенных участков атласа.
// Для отдельного канала результат остаётся между цветами четырёх
// ближайших точек. Так у светлых линий не появляется тёмный ореол.
vec3 cubic(vec3 a, vec3 b, vec3 c, vec3 d, float f) {
	vec3 tangents = mix(c - a, b - d, f);
	vec3 value = mix(b, c, f * f * (3.0 - 2.0 * f)) + 0.5 * f * (1.0 - f) * tangents;
	vec3 bottom = min(b, c);
	vec3 top = max(b, c);
	vec3 span = top - bottom;
	vec3 part = (value - bottom) / max(span, vec3(0.0001));
	vec3 edge = smoothstep(vec3(0.075), vec3(0.925), part);
	return mix(value, bottom + edge * span, smoothstep(vec3(0.15), vec3(0.39), span));
}

vec3 paint_zoom(sampler2D sheet, vec2 uv) {
	vec2 p = uv * vec2(textureSize(sheet, 0)) - vec2(0.5);
	vec2 f = fract(p);
	ivec2 cell = ivec2(floor(p));
	if (any(lessThan(cell, ivec2(1))) || any(greaterThan(cell, textureSize(sheet, 0) - ivec2(3)))) {
		return textureLod(sheet, uv, 0.0).rgb;
	}
	vec3 rows[4];
	vec3 lower = vec3(1.0);
	vec3 upper = vec3(0.0);
	for (int i = 0; i < 4; ++i) {
		ivec2 k = cell + ivec2(0, i - 1);
		vec3 a = texelFetch(sheet, k - ivec2(1, 0), 0).rgb;
		vec3 b = texelFetch(sheet, k, 0).rgb;
		vec3 c = texelFetch(sheet, k + ivec2(1, 0), 0).rgb;
		vec3 d = texelFetch(sheet, k + ivec2(2, 0), 0).rgb;
		rows[i] = cubic(a, b, c, d, f.x);
		if (i == 1 || i == 2) {
			lower = min(lower, min(b, c));
			upper = max(upper, max(b, c));
		}
	}
	return clamp(cubic(rows[0], rows[1], rows[2], rows[3], f.y), lower, upper);
}

// Две большие панели и узкая правая вставка на атласе GLB.
// У модели из архива для интерьера выделен отдельный материал.
bool panel_area(vec2 p) {
#ifdef TANDEM
	return (p.x > 238.0 && p.x < 367.0 && p.y > 2110.0 && p.y < 2290.0)
		|| (p.x > 2270.0 && p.x < 2408.0 && p.y > 3220.0 && p.y < 3404.0)
		|| (p.x > 2408.0 && p.x < 2458.0 && p.y > 3364.0 && p.y < 3404.0);
#else
	return true;
#endif
}

// Мелкая шероховатость матового слоя, закреплённая в UV.
// След пикселя плавно гасит зерно при отдалении.
vec2 enamel(vec2 p) {
	vec3 h = fract(p.xyx * vec3(0.1031, 0.11369, 0.13787));
	h += dot(h, h.yzx + 19.19);
	return fract((h.xx + h.yz) * h.zy) - 0.5;
}

#ifndef TANDEM
// Участки S25-14, 15 и 17. Уточняем только края различимых
// прямых пятен. Цвет каждого берём в середине его исходной полосы.
vec3 strip_paint(vec2 p, vec3 original, float pixel) {
	bool side_panel = p.x > 86.8 && p.x < 99.6 && p.y > 90.2 && p.y < 120.8;
	bool inset = p.x > 110.0 && p.x < 128.2 && p.y > 89.5 && p.y < 104.9;
	bool center_panel = p.x > 325.7 && p.x < 329.2 && p.y > 233.0 && p.y < 245.1;
	if (!side_panel && !inset && !center_panel) {
		return original;
	}
	vec4 span;
	vec2 sample_at;
	if (center_panel) {
		span = vec4(327.0, 234.0, 328.0, 244.82);
		sample_at = vec2(327.5, clamp(p.y, 235.0, 243.8));
	} else if (inset) {
		if (p.x < 113.7) {
			span = vec4(112.0, 96.04, 113.0, 104.05);
		} else if (p.x < 120.0) {
			span = vec4(115.0, 91.0, 116.0, 103.94);
		} else if (p.x < 125.0) {
			span = vec4(123.0, 99.04, 124.0, 103.99);
		} else {
			span = vec4(126.0, 90.94, 127.0, 104.02);
		}
		sample_at = vec2(span.x + 0.5, clamp(p.y, span.y + 0.7, span.w - 0.7));
	} else if (p.x < 89.9) {
		if (p.y < 97.45) {
			span = vec4(87.15, 92.16, 89.03, 96.99);
		} else if (p.y < 103.30) {
			span = vec4(87.15, 97.99, 89.03, 102.72);
		} else if (p.y < 109.33) {
			span = vec4(87.15, 103.98, 89.03, 108.67);
		} else if (p.y < 114.52) {
			span = vec4(87.15, 109.98, 89.03, 113.99);
		} else {
			span = vec4(87.15, 115.02, 89.03, 119.02);
		}
		sample_at = vec2(88.24, (span.y + span.w) * 0.5);
	} else if (p.x > 93.42 && p.x < 96.33 && p.y > 102.9) {
		span = vec4(94.76, 104.0, 95.97, 120.01);
		sample_at = vec2(95.5, clamp(p.y, 104.8, 119.2));
	} else if (p.x >= 96.33) {
		span = vec4(97.01, 91.13, 98.61, 117.85);
		sample_at = vec2(97.58, clamp(p.y, 92.7, 116.4));
	} else {
		return original;
	}
	vec2 d = max(span.xy - p, p - span.zw);
	float edge = min(max(d.x, d.y) + 0.08, 0.0) + length(max(d + 0.08, vec2(0.0))) - 0.08;
	float aa = max(0.104, pixel * 0.78);
	float cover = 1.0 - smoothstep(-aa, aa, edge);
	vec2 size = vec2(textureSize(dye, 0));
	vec3 ink = textureLod(dye, sample_at / size, 0.0).rgb;
	vec2 side = vec2(p.x < sample_at.x ? span.x - 0.52 : span.z + 0.52, p.y);
	vec3 under = textureLod(dye, side / size, 0.0).rgb;
	float weight = 1.0 - smoothstep(0.17, 0.66, edge);
	return mix(original, mix(under, ink, cover), weight * (side_panel ? 0.91 : 0.83));
}
#endif

void fragment() {
	vec3 color = texture(dye, UV).rgb;
	vec3 spec = texture(surface, UV).rgb;
	vec3 bump = texture(mesh_normal, UV).rgb;
#ifdef TANDEM
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
		BINORMAL = -BINORMAL;
		TANGENT = -TANGENT;
	}
	METALLIC = spec.b;
	ROUGHNESS = spec.g;
#else
	// В MTL карта Ks задаёт силу блика по эмали.
	SPECULAR = 0.5 + 0.19 * spec.r;
	ROUGHNESS = 0.64 - 0.21 * spec.r;
#endif
	vec2 texel = UV * vec2(textureSize(dye, 0));
	vec2 footprint = fwidth(texel);
	float pixel = max(footprint.x, footprint.y);
	float weight = 1.0 - smoothstep(0.32, 0.905, pixel);
	if (weight > 0.0 && panel_area(texel)) {
		vec3 paint = paint_zoom(dye, UV);
#ifndef TANDEM
		paint = strip_paint(texel, paint, pixel);
#endif
		color = mix(color, paint, weight);
		float grain = 1.0 - smoothstep(0.142, 0.62, pixel);
		vec2 pores = enamel(floor(texel * 4.0));
		bump.xy += pores * (0.039 * grain / max(0.25, relief));
		ROUGHNESS = clamp(ROUGHNESS + pores.y * 0.14 * grain, 0.08, 1.0);
	}
	NORMAL_MAP = bump;
	NORMAL_MAP_DEPTH = relief;
	ALBEDO = color;
#ifdef TANDEM
	// Затенение, запечённое в вершинах GLB.
	ALBEDO *= COLOR.rgb;
#endif
}
