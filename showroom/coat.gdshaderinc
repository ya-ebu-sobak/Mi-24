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
		color = mix(color, paint_zoom(dye, UV), weight);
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
