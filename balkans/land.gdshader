shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
#include "res://balkans/air.gdshaderinc"
#include "res://balkans/sea.gdshaderinc"

uniform float wave_time = 0.0;
uniform bool terrain_detail = true;

varying vec3 from_eye;
varying vec3 slope;
varying float height_m;
varying float shore;

void vertex() {
	height_m = VERTEX.y;
	// Для маски воды ограничиваем влияние высоких скал на форму берега.
	shore = sign(height_m) * sqrt(min(abs(height_m), 16.0) * 7.0);
	VERTEX.y = max(0.0, VERTEX.y);
	from_eye = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - CAMERA_POSITION_WORLD;
	slope = MODEL_NORMAL_MATRIX * NORMAL;
}

// Группы соседних полей имеют общее направление. На краях чередуем
// просёлочные дороги и живые изгороди, вблизи добавляем ряды посевов.
vec3 fields(vec2 p, vec4 region, float pixel) {
	float sector = floor(region.r * 4.0 + region.b * 2.0);
	vec2 axis = normalize(vec2(1.0, sector * 0.48 - 1.37));
	vec2 warped = p + (region.gb - 0.5) * 92.0;
	vec2 rows = vec2(dot(warped, axis), dot(warped, vec2(-axis.y, axis.x)));
	rows /= vec2(123.0, 288.0);
	vec2 group = textureLod(grain, (vec2(floor(rows.y), sector) + 0.5) / 128.0, 0.0).rg;
	rows.x = rows.x * (0.59 + group.x * 1.37) + group.y;
	vec4 seed = textureLod(grain, (floor(rows) + 0.5) / 128.0, 0.0);
	vec3 hay = mix(vec3(0.449, 0.435, 0.249), vec3(0.856, 0.701, 0.374), seed.r);
	vec3 crop = mix(vec3(0.209, 0.404, 0.228), vec3(0.552, 0.678, 0.328), seed.b);
	vec3 land = mix(hay, crop, smoothstep(0.16, 0.68, seed.g));
	if (terrain_detail) {
		float lines = cos(rows.x * (66.0 + seed.b * 17.0));
		land *= 1.0 + lines * 0.049 * (1.0 - smoothstep(0.91, 2.57, pixel));
		vec2 edge = (0.5 - abs(fract(rows) - 0.5)) * vec2(123.0, 288.0);
		float line = min(edge.x, edge.y);
		float plot = edge.x < edge.y ? floor(rows.x + 0.5) : floor(rows.y + 0.5);
		float lane = textureLod(grain, (vec2(plot, sector) + 0.5) / 128.0, 0.0).b;
		vec3 verge = mix(vec3(0.084, 0.271, 0.212), vec3(0.754, 0.626, 0.408), smoothstep(0.68, 0.86, lane));
		float hedge = 1.0 - smoothstep(0.7, 3.4 + min(pixel, 4.5), line);
		land = mix(land, verge, hedge * 0.59 * (1.0 - smoothstep(3.0, 12.5, pixel)));
	}
	return mix(land, vec3(0.511, 0.574, 0.294), smoothstep(17.0, 78.0, pixel));
}

vec3 terrain(vec2 p, float h, vec3 normal, float coverage, float pixel) {
	// В этой проекции положительное направление Y — на юг от 42° с. ш.
	float south = smoothstep(-105000.0, 552000.0, p.y);
	float dry = south * (1.0 - smoothstep(533.0, 1530.0, h));
	vec4 region = smooth_grain(ATLAS_TURN * p / 2160.0);
	vec4 grove = smooth_grain(p / 247.0);
	vec4 brush = noise4(ATLAS_TURN * p / 51.0);
	vec4 clump = noise4(p / 9.2);
	float detail = (clump.r - 0.5) * 0.43;
	float crown = clump.b - 0.5;
	if (terrain_detail && pixel < 12.0) {
		float near_color = 1.0 - smoothstep(4.8, 12.0, pixel);
		vec2 uv = ATLAS_TURN * p / 4.1 + (clump.gb - 0.5) * 0.68;
		vec4 leaves = noise4(uv);
		float shade = noise4(uv + vec2(-0.51, 0.68)).r;
		detail += (leaves.g - 0.5) * 0.29 * near_color;
		float light = smoothstep(0.14, 0.76, leaves.r) - smoothstep(0.16, 0.82, shade);
		crown = mix(crown, light, near_color);
		if (pixel < 2.1) {
			vec4 leaf = noise4(uv * 4.3 + leaves.rg * 0.42);
			float fine = 1.0 - smoothstep(0.57, 2.1, pixel);
			detail += (leaf.r - 0.5) * 0.33 * fine;
			crown += (leaf.g - 0.5) * 0.42 * fine;
		}
	}
	float rough = 0.54 * (grove.r - 0.5) + (brush.r - 0.5) * 0.43 + detail;
	float steep = 1.0 - normal.y;
	float aspect = dot(normal, sunlight);
	float moisture = region.g * 0.49 + grove.g * 0.33 + brush.g * 0.18 - dry * 0.072;
	float trees = smoothstep(0.438, 0.563, moisture + rough * 0.29 + 0.145 * smoothstep(75.0, 460.0, h));
	trees *= 1.0 - smoothstep(1360.0, 1800.0, h - rough * 304.0 - grove.a * 108.0);
	vec3 woods = mix(vec3(0.061, 0.213, 0.19), vec3(0.257, 0.431, 0.217), grove.a + rough * 0.25);
	woods *= 0.94 + 0.409 * crown + detail * 0.64;
	woods *= mix(vec3(1.0), vec3(1.23, 0.98, 0.89), dry);
	vec3 grass = mix(vec3(0.286, 0.502, 0.273), vec3(0.624, 0.661, 0.337), 0.74 * region.b + dry * 0.23 + 0.081);
	grass *= mix(vec3(1.0), vec3(1.158, 0.918, 0.934), dry);
	vec3 land = mix(grass * (0.90 + brush.b * 0.20 + detail * 0.24), woods, trees);
	float farm = (1.0 - smoothstep(0.002, 0.011, steep)) * (1.0 - smoothstep(446.0, 855.0, h));
	farm *= (1.0 - dry * 0.49) * (1.0 - smoothstep(0.483, 0.60, moisture + rough * 0.18));
	if (farm > 0.01) {
		land = mix(land, fields(p + 12.0 * grove.rg, region, pixel), farm);
	}
	// Серые выступы и светлые осыпи разбивают линию снега. Слоистая
	// порода следует перепадам высоты, не меняя геометрию склона.
	vec2 stone_uv = (ATLAS_TURN * p) / vec2(129.0, 208.0) + h * vec2(0.0017, 0.0064);
	stone_uv += 0.61 * grove.ba + 0.33 * brush.rg;
	vec4 ridge = noise4(stone_uv);
	float crag = 1.0 - abs(2.0 * ridge.g - 1.0);
	float scree = smoothstep(0.058, 0.142, steep + 0.05 * rough + 0.047 * (ridge.a - 0.5));
	scree = max(scree, smoothstep(1710.0, 2120.0, h + rough * 416.0));
	float relief = 0.0;
	if (terrain_detail) {
		float upstream = noise4(stone_uv + vec2(-0.15, 0.315)).g;
		vec2 shard_uv = ATLAS_TURN * stone_uv * vec2(4.6, 3.1) + 0.38 * clump.gb;
		float shard = noise4(shard_uv).r;
		float side = noise4(shard_uv + vec2(-0.12, 0.30)).r;
		relief = 0.53 * (crag + abs(2.0 * upstream - 1.0) - 1.0) + shard - side;
		aspect += 0.39 * relief * scree;
	}
	float warm = smoothstep(-0.27, 0.81, aspect + 0.36 * rough + 0.26 * (ridge.r - 0.5));
	vec3 rock = mix(vec3(0.342, 0.393, 0.456), vec3(0.592, 0.519, 0.451), warm);
	rock *= 0.715 + 0.254 * crag + 0.144 * crown + 0.187 * ridge.r + 0.134 * rough;
	land = mix(land, rock, scree);
	float snowline = h - 2080.0 - 156.0 * south - (aspect - 0.31) * 273.0 + 388.0 * rough;
	float snow = smoothstep(-82.0, 95.0, snowline);
	snow *= 1.0 - smoothstep(0.029, 0.143, steep + (crag - 0.5) * 0.101 + rough * 0.176 + 0.041 * relief);
	land = mix(land, mix(vec3(0.812, 0.881, 0.942), vec3(0.964, 0.949, 0.906), warm), snow);
	float beach = (1.0 - smoothstep(0.0, 12.0, h + rough * 8.0)) * (1.0 - smoothstep(0.33, 1.0, coverage));
	land = mix(land, vec3(0.891, 0.764, 0.512), beach);
	// Тёплые солнечные склоны и холодные тени.
	float shade = 1.0 - 0.24 * smoothstep(0.41, 0.80, region.a + rough * 0.21);
	vec3 light = vec3(0.321, 0.397, 0.482) + vec3(1.734, 1.528, 1.232) * max(0.0, aspect + rough * 0.081) * shade;
	vec3 lit = land * light * (1.04 + rough * 0.25);
	// Сохраняем оттенки снега на самых ярких склонах.
	vec3 bright = max(lit - 0.68, vec3(0.0));
	return min(lit, vec3(0.68)) + 0.34 * (1.0 - exp(-2.94 * bright));
}

void fragment() {
	float dist = length(from_eye);
	vec3 ray = from_eye / max(0.01, dist);
	float mist_end = simple ? 24750.0 : 35600.0;
	vec3 haze = dome(vec3(ray.x, 0.0, ray.z));
	// Площадь пикселя на местности. Под скользящим углом не смываем
	// делянки, которые ещё различимы поперёк направления взгляда.
	vec2 dx = dFdx(UV);
	vec2 dy = dFdy(UV);
	float pixel = sqrt(abs(dx.x * dy.y - dx.y * dy.x));
	vec3 base = haze;
	if (dist < mist_end) {
		float h = height_m;
		// Изгибы прибоя привязаны к местности. На склонах быстро
		// возвращаем исходную высоту, чтобы вода оставалась у подножия.
		if (COLOR.a < 0.999 && h > -6.99 && h < 22.0) {
			float inlet = (smooth_grain(ATLAS_TURN * UV / 119.0).b - 0.5) * 8.4;
			if (terrain_detail) {
				inlet += (noise4(UV / 21.0).g - 0.5) * 2.47;
			}
			float coast = shore + inlet * smoothstep(0.0, 0.35, COLOR.a);
			h = mix(coast, h, max(smoothstep(0.64, 1.0, COLOR.a), smoothstep(9.0, 22.0, h)));
		}
		if (h <= 0.0) {
			base = water(UV, h, ray, dist, wave_time);
		} else {
			base = terrain(UV, h, normalize(slope), COLOR.a, pixel);
		}
		base = aerial(base, haze, ray, dist, mist_end);
	}
	ALBEDO = palette(base);
}
