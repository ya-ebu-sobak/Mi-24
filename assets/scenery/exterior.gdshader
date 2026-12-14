shader_type spatial;

uniform sampler2D facade : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D profile : filter_nearest, repeat_disable;

varying vec2 site;
varying flat vec4 wall;
varying flat vec2 finish;
varying flat vec3 paint;

void vertex() {
	vec3 size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	float id = INSTANCE_CUSTOM.z * 0.25;
	float seed = fract(id * 0.618034 + 0.07);
	finish = vec2(floor(fract(id * 0.754878 + 0.43) * 4.0), seed);
	vec3 hue = mix(vec3(0.82, 0.91, 1.02), vec3(1.15, 0.89, 0.71), seed);
	paint = COLOR.rgb * hue * 1.19;
	if (OUTPUT_IS_SRGB) {
		paint = sqrt(paint);
	}

	// Отрицательная поправка у дома задаёт высоту ската. У цоколя
	// она положительна и равна расстоянию от карниза до стыка.
	float rise = max(0.0, -INSTANCE_CUSTOM.w);
	if (NORMAL.y > 0.5 && rise > 0.0) {
		bool turned = size.z > size.x;
		vec2 span = (turned ? size.zx : size.xz) * 0.5;
		float ridge = max(span.x - span.y, span.x * 0.09);
		site = VERTEX.xz * span * 2.0;
		if (abs(VERTEX.z) < 0.1) {
			site.x = sign(VERTEX.x) * ridge;
		} else {
			VERTEX.y -= rise / size.y;
		}
		VERTEX.xz = (turned ? vec2(site.y, -site.x) : site) / size.xz;
		wall = vec4(-1.0, span, ridge);
	} else if (abs(NORMAL.y) > 0.5) {
		site = (size.x > size.z ? VERTEX.xz : VERTEX.zx) + 0.5;
		if (seed > 0.5) {
			site = 1.0 - site;
		}
		wall = vec4(0.0);
	} else {
		if (VERTEX.y > 0.0) {
			VERTEX.y -= rise / size.y;
		}
		float side = NORMAL.z > 0.5 ? 0.0 : (NORMAL.x > 0.5 ? 1.0 : (NORMAL.z < -0.5 ? 2.0 : 3.0));
		float width = abs(NORMAL.x) > 0.5 ? size.z : size.x;
		// Порядок стен и ширина ячейки совпадают с Houses.layout.
		float count = clamp(floor(width / 3.25 + 0.5), 3.0, 8.0);
		wall = vec4(count, width, INSTANCE_CUSTOM.z + side, INSTANCE_CUSTOM.x);
		site.x = (VERTEX.x * NORMAL.z - VERTEX.z * NORMAL.x + 0.5) * count;
		site.y = ((0.5 - VERTEX.y) * size.y + INSTANCE_CUSTOM.w) / INSTANCE_CUSTOM.x;
		finish.y = INSTANCE_CUSTOM.y;
	}
}

void fragment() {
	vec3 tint;
	if (wall.x < 0.0) {
		// Координаты на скате в метрах. Черепицу повторяем от карниза.
		vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
		NORMAL = dot(n, VIEW) < 0.0 ? -n : n;
		vec2 edge = wall.yz - abs(site);
		float across = dot(site, vec2(UV.y, -UV.x));
		float up = dot(wall.yz, abs(UV)) - dot(site, UV);
		vec2 tile = vec2(across, up) / vec2(2.16, 2.88);
		vec2 scale = vec2(112.0 / 1024.0, 112.0 / 512.0);
		vec2 uv = vec2(904.0 / 1024.0, 392.0 / 512.0) + fract(tile) * scale;
		vec3 clay = textureGrad(facade, uv, dFdx(tile) * scale, dFdy(tile) * scale).rgb;
		vec3 avg = OUTPUT_IS_SRGB ? vec3(0.655, 0.380, 0.268) : vec3(0.407, 0.126, 0.062);
		float blur = max(0.012, length(fwidth(site)) * 0.5);
		clay = mix(clay, avg, smoothstep(0.065, 0.21, blur));
		// Выпуклые планки на рёбрах скатов и коньке.
		float run = wall.y - wall.w;
		float hip = abs(edge.x - edge.y * (run / wall.z)) * 0.7071;
		float top = max(abs(site.y), abs(site.x) - wall.w);
		float seam = min(hip, top);
		float strip = 1.0 - smoothstep(0.14 - blur, 0.14 + blur, seam);
		float cap = abs(fract(hip < top ? edge.y * 3.5 : site.x * 2.5) - 0.5);
		float relief = mix(1.45, 0.5, smoothstep(0.0, 0.13, seam));
		relief *= mix(0.65, 1.02, smoothstep(0.0, 0.09, cap));
		clay = mix(clay, avg * (OUTPUT_IS_SRGB ? sqrt(relief) : relief), strip * (1.0 - smoothstep(0.08, 0.24, blur)));
		vec3 accent = mix(vec3(0.72, 0.66, 0.65), vec3(1.18, 1.11, 1.03), fract(finish.y * 2.7));
		tint = clay * (OUTPUT_IS_SRGB ? sqrt(accent) : accent);
	} else if (wall.x == 0.0) {
		vec2 uv = (vec2(514.0, 2.0) + site * vec2(508.0, 380.0)) / vec2(1024.0, 512.0);
		vec3 zinc = texture(facade, uv).rgb;
		vec3 accent = mix(vec3(0.57, 0.71, 0.81), vec3(1.09, 0.62, 0.43), fract(finish.y * 3.7));
		tint = zinc * (OUTPUT_IS_SRGB ? sqrt(accent) : accent);
	} else {
		// Масштаб окон в метрах. Сверху вниз продолжаем ряды через
		// стык стены с фундаментом, даже если вход оказался ниже него.
		vec2 bay = floor(site);
		vec2 pos = site - bay;
		vec2 scale = vec2(0.125, 0.25);
		vec2 dx = dFdx(site) * scale;
		vec2 dy = dFdy(site) * scale;
		ivec2 key = ivec2(int(clamp(bay.x, 0.0, wall.x - 1.0)), int(wall.z));
		float code = round(texelFetch(profile, key, 0).r * 255.0);
		bool entrance = code > 254.5;
		bool door = entrance && bay.y == finish.y - 1.0;
		float grade = entrance ? finish.y * wall.w : code * 0.125;
		bool clear = (bay.y + 0.805) * wall.w + 0.08 < grade;
		float variant = floor(fract(dot(bay, vec2(0.714, 0.337)) + wall.z * 0.619) * 3.0);
		vec2 cell = vec2(finish.x, door ? 3.0 : variant);
		bool basement = bay.y >= finish.y;
		if (basement) {
			cell = vec2(clear ? 5.0 : 4.0, 3.0);
		} else if (!clear && !door) {
			cell = vec2(6.0, 3.0);
		} else {
			pos.x = (pos.x - 0.5) * max(1.0, wall.y / wall.x / 3.25) + 0.5;
			float pivot = door ? 1.0 : 0.5;
			pos.y = (pos.y - pivot) * max(1.0, wall.w / 3.25) + pivot;
		}
		vec2 uv = (cell + clamp(pos, vec2(0.022), vec2(0.978))) * scale;
		vec3 surface = textureGrad(facade, uv, dx, dy).rgb;
		tint = surface * paint;
		float y = site.y * wall.w;
		float level = finish.y * wall.w - y;
		float blur = max(0.012, fwidth(y) * 0.6);
		float edge = min(site.x, wall.x - site.x) * wall.y / wall.x;
		float corner = 1.0 - smoothstep(0.13 - blur, 0.13 + blur, edge);
		float base = 1.0 - smoothstep(0.22 - blur, 0.22 + blur, level);
		float entry = door ? 1.0 - smoothstep(0.29, 0.32, abs(pos.x - 0.5)) : 0.0;
		if (!basement) {
			tint = mix(tint, paint * 0.93, corner * 0.55);
			tint = mix(tint, paint * (OUTPUT_IS_SRGB ? 0.61 : 0.37), base * (1.0 - entry));
		}
		// Водоотлив и тень под карнизом.
		float cornice = 1.0 - smoothstep(0.19 - blur, 0.19 + blur, y);
		float drip = 1.0 - smoothstep(0.09 - blur, 0.09 + blur, y);
		float eave = 0.49 + 0.51 * smoothstep(0.18, 0.64, y);
		tint *= OUTPUT_IS_SRGB ? sqrt(eave) : eave;
		tint = mix(tint, paint * 0.91, cornice);
		tint = mix(tint, paint * (OUTPUT_IS_SRGB ? 0.49 : 0.24), drip);
		float shade = 0.81 + 0.19 * smoothstep(-0.22, 0.68, level);
		tint *= OUTPUT_IS_SRGB ? sqrt(shade) : shade;
	}
	ALBEDO = tint;
	ROUGHNESS = 0.89;
	SPECULAR = 0.15;
}
