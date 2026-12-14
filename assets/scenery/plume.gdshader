shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, skip_vertex_transform, fog_disabled, blend_premul_alpha;

uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform sampler2D floor_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec2 wind;
uniform float seconds = 0.0;
uniform float daylight = 1.0;
instance uniform vec3 window = vec3(-9.0, 1000000.0, 1000000.0);

varying vec4 lamp;
varying vec2 card;
varying vec4 state;
varying vec4 swirl;

void vertex() {
	card = VERTEX.xy;
	float kind = VERTEX.z;
	float seed = fract(dot(MODEL_MATRIX[3].xz, vec2(0.7912, 0.3141)));
	float offset = UV.x;
	float shape = fract(UV.y + seed);
	float t = seconds + seed * 13.0;
	float since = seconds - window.x;
	float left = window.z - seconds;
	float hot = smoothstep(0.0, 0.55, since) * smoothstep(0.0, 1.45, window.y - seconds);
	float a = smoothstep(0.0, 0.25, since) * smoothstep(0.0, 1.8, left);
	float pulse = 0.5 + 0.30 * sin(7.0 * t) + 0.20 * sin(13.8 * t + 0.5);
	float scale = max(0.001, length(MODEL_MATRIX[0].xyz));
	vec3 center = MODELVIEW_MATRIX[3].xyz;
	float pixels = scale * PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y * 0.5 / max(-center.z, 0.01);
	vec3 up = VIEW_MATRIX[1].xyz;
	lamp = vec4(center + up * (0.47 * scale), 1.0 / scale);
	vec3 breeze = mat3(VIEW_MATRIX) * vec3(wind.x, 0.0, wind.y);
	float age = 0.0;
	vec3 pos = vec3(0.0);
	swirl = vec4(shape, pulse, t, 0.0);
	if (kind < 0.5) {
		// Сначала клубы поднимаются быстро. По мере остывания их относит ветром.
		age = fract(t * 0.125 + offset);
		float travel = age * 8.0;
		// Температуру берём на момент появления, чтобы клубы не падали при затухании.
		float heat = smoothstep(0.0, 1.45, window.y - seconds + travel);
		float cool = smoothstep(0.0, max(1.0, window.z - window.y), seconds - travel - window.y);
		a *= (1.0 - 0.72 * sqrt(cool)) * smoothstep(0.0, 12.0, left + travel);
		float tail = clamp((window.z - window.y) * 0.7, 0.0, 4.0);
		a *= smoothstep(0.0, 0.45, since - travel) * smoothstep(0.0, 0.7, left + travel - tail);
		a *= smoothstep(0.0, mix(0.026, 0.08, heat), age) * (1.0 - smoothstep(0.28, 1.0, age));
		float radius = (0.56 + sqrt(age) * 2.65) * (0.81 + 0.35 * shape);
		float roll = t * 0.89 - age * 4.7;
		vec2 sway = vec2(sin(roll), cos(roll * 1.3)) * (0.12 + 0.60 * age);
		sway += vec2(cos(shape * TAU), sin(shape * TAU)) * radius * 0.32;
		// Без пламени лёгкая струя дольше держится у самой земли.
		float warm = mix(heat, 1.0, smoothstep(0.0, 0.15, age));
		sway *= mix(0.42, 1.0, warm);
		float start = mix(0.08, 0.76, heat);
		pos = up * (start + age * (15.6 - 4.1 * age) * mix(0.30, 1.0, warm));
		pos += mat3(VIEW_MATRIX) * vec3(sway.x, 0.0, sway.y);
		pos += breeze * travel * (0.24 + age * 0.76);
		pos.xy += card * radius;
		float angle = shape * TAU + age * (4.5 * shape - 2.0);
		vec2 axis = vec2(cos(angle), sin(angle));
		vec2 q = mat2(axis, vec2(-axis.y, axis.x)) * card;
		swirl = vec4(q * 0.163 + vec2(shape, shape * 4.1 - 0.28 * age), pulse, shape);
	} else if (kind < 1.5) {
		pos = up * 0.58;
		pos.xy += card * 3.7;
		// Сажа набирает плотность медленнее пламени и исчезает с последним дымом.
		swirl.z = smoothstep(0.2, 3.0, since) * smoothstep(0.0, 9.0, left);
	} else if (kind < 2.5) {
		// Основания языков распределены по земле. Сверху видны короткие языки.
		float y = 0.5 + card.y * 0.5;
		float side = offset < 0.1 ? 0.0 : sign(cos(offset * TAU * 2.5));
		float low = step(0.5, offset);
		float size = 1.0 - abs(side) * 0.35 - low * 0.27;
		float height = y * (2.32 + 0.23 * pulse + 0.15 * sin(t * 4.3 + shape * TAU)) * size;
		pos = up * (height - 0.088) + breeze * (height * height * 0.095);
		vec3 ground = vec3(0.0, 0.0, 1.0) - up * up.z;
		ground /= max(0.05, length(ground));
		pos += ground * (0.57 * low + abs(side) * 0.13 - 0.12);
		pos.x += card.x * 0.83 * size + side * (0.37 - low * 0.16);
		pos.y += 0.49 * size * card.y * smoothstep(0.44, 0.99, abs(up.z));
		a *= hot;
		swirl.z = t * (0.92 + 0.23 * shape);
		swirl.w = low;
	} else {
		age = fract(t * 0.53 + offset);
		float height = (0.43 + age * (3.6 - 1.1 * age)) * (0.79 + 0.60 * shape);
		pos = height * up + breeze * age * age * 1.1;
		pos.x += (shape - 0.5) * 1.25 + sin(t * 6.3 + shape * 23.2) * 0.14;
		pos.xy += card * vec2(0.010, 0.039) * (0.76 + shape);
		a *= hot * smoothstep(9.0, 26.0, pixels) * smoothstep(0.0, 0.12, age);
		a *= (1.0 - smoothstep(0.4, 1.0, age)) * (0.68 + 0.32 * sin(19.0 * t + shape * 15.0));
	}
	state = vec4(kind, age, a, hot);
	VERTEX = center + scale * pos;
	if (kind > 0.5 && kind < 1.5) {
		// Свет на предметах рисуется по глубине сцены. Плоскость не должна их отсекать.
		VERTEX *= max(0.12, 1.0 - 2.95 * scale / max(0.01, -VERTEX.z));
	}
	// Невидимые частицы не занимают экран после затухания.
	if (a < 0.0005) {
		VERTEX = vec3(0.0, 0.0, -1.0);
	}
}

vec3 point_at(vec2 uv, mat4 inverse_projection) {
	float z = textureLod(floor_depth, uv, 0.0).r;
	vec4 p = inverse_projection * vec4(uv * 2.0 - 1.0, OUTPUT_IS_SRGB ? z * 2.0 - 1.0 : z, 1.0);
	return p.xyz / max(0.00001, p.w);
}

void fragment() {
	float kind = state.x;
	float age = state.y;
	float a = state.z;
	vec3 tint = vec3(0.0);
	vec3 glow = vec3(0.0);
	if (kind < 0.5) {
		// Два слоя шума вращаются и перетекают друг в друга при подъёме.
		vec2 uv = swirl.xy;
		float coarse = texture(grain, uv).r;
		float small = texture(grain, uv * 2.27 + vec2(coarse * 0.16, -age * 0.38)).r;
		float billow = mix(coarse, small, 0.29);
		float mass = 0.73 - dot(card, card) + (billow - 0.5) * 1.55;
		float cloud = smoothstep(-0.10, 0.69, mass);
		float slope = coarse - texture(grain, uv + vec2(-0.021, 0.034)).r;
		float light = clamp(0.52 + 0.29 * card.y - 0.26 * card.x + (small - 0.5) * 0.73 + slope * 0.67 - cloud * 0.32, 0.0, 1.0);
		vec3 ash = mix(vec3(0.145, 0.135, 0.135), vec3(0.70, 0.69, 0.65), light);
		tint = ash * mix(vec3(0.50, 0.47, 0.56), vec3(1.0), daylight);
		tint += vec3(0.39, 0.155, 0.023) * state.w * (1.0 - smoothstep(0.0, 0.18, age));
		if (age < 0.12) {
			float gap = lamp.w * (VERTEX.z - point_at(SCREEN_UV, INV_PROJECTION_MATRIX).z);
			a *= mix(smoothstep(0.0, 0.22, gap), 1.0, smoothstep(0.09, 0.12, age));
		}
		a *= cloud * (0.41 + billow * 0.35) * (1.0 - smoothstep(0.74, 1.0, dot(card, card)));
	} else if (kind < 1.5) {
		// Рассеянный свет вокруг костра ложится и на склон, и на мелкие камни.
		vec3 hit = point_at(SCREEN_UV, INV_PROJECTION_MATRIX);
		vec3 delta = (lamp.xyz - hit) * lamp.w;
		float d2 = max(0.0001, dot(delta, delta));
		vec3 n = cross(dFdx(hit), dFdy(hit));
		n *= inversesqrt(max(0.00000000001, dot(n, n)));
		float cosine = max(0.0, dot(n, delta) * inversesqrt(d2) * sign(-dot(n, hit)));
		float light = max(0.0, 1.0 - d2 * 0.095);
		float bounce = light * light * (0.15 + 0.85 * cosine) / (0.55 + d2 * 1.8);
		float halo = max(0.0, 1.0 - 3.0 * dot(card, card)) * smoothstep(-1.65, -0.1, delta.z);
		halo *= halo * halo;
		float e = bounce * mix(0.56, 0.33, daylight) + halo * 0.12;
		glow = vec3(1.0, 0.23, 0.031) * e * (0.81 + swirl.y * 0.44) * a * state.w;
		// По глубине находим поверхность у основания. Не рисуем на небе
		// или на предметах между камерой и источником света.
		vec3 local = mat3(INV_VIEW_MATRIX) * delta - vec3(0.0, 0.47, 0.0);
		float mask = 1.0 - smoothstep(0.26, 0.79, abs(local.y));
		vec2 base = local.xz * vec2(0.88, 1.12);
		vec2 uv = base * 0.17 + vec2(swirl.x, swirl.w);
		float coarse = texture(grain, uv).r;
		float fine = texture(grain, uv * 5.41).r;
		float ash = dot(base, base) - 1.8 * (coarse - 0.5) - 0.42 * (fine - 0.5);
		tint = vec3(0.13, 0.10, 0.08) * (0.48 + fine);
		float flecks = smoothstep(0.50, 0.84, fine + 0.41 * (coarse - 0.5));
		flecks += (1.0 - smoothstep(0.0, 0.69, ash)) * (0.56 + 0.33 * swirl.y);
		glow += vec3(0.99, 0.23, 0.015) * flecks * (1.0 - smoothstep(0.18, 1.38, ash)) * state.w * mask * a;
		a *= mask * swirl.z * (1.0 - smoothstep(0.25, 2.78, ash)) * 0.82;
	} else if (kind < 2.5) {
		float y = card.y * 0.5 + 0.5;
		float t = swirl.z;
		vec2 p = vec2(card.x, y);
		vec2 uv = p * vec2(0.31, 0.32) + vec2(swirl.x, -0.43 * t);
		float wave = texture(grain, uv).r - 0.5;
		float wick = texture(grain, p * vec2(0.57, 0.26) + vec2(wave * 0.27, -0.55 * t)).r - 0.5;
		float detail = texture(grain, uv * 2.86 + vec2(wick * 0.21, 0.21 * t)).r - 0.5;
		float x = card.x + (0.1 + 0.72 * y) * wave;
		float fuel = 0.94 - 1.21 * y - abs(x) * 0.93 + 0.61 * wave + 0.98 * wick + 0.32 * detail;
		float heat = clamp(fuel * 1.38 + 0.12, 0.0, 1.0);
		tint = mix(vec3(0.92, 0.105, 0.012), vec3(1.0, 0.63, 0.092), smoothstep(0.03, 0.51, heat));
		tint = mix(tint, vec3(1.0, 0.974, 0.675), smoothstep(0.43, 0.93, heat));
		float gap = lamp.w * (VERTEX.z - point_at(SCREEN_UV, INV_PROJECTION_MATRIX).z);
		// При взгляде вдоль земли одинаковой высоте соответствует больший зазор в глубину.
		float softness = 0.18 / max(0.19, abs(VIEW_MATRIX[1].z));
		a *= smoothstep(0.0, softness, gap);
		a *= smoothstep(-0.18, 0.125, fuel) * smoothstep(0.0, 0.167 + detail * 0.19, y);
		a *= (1.0 - smoothstep(0.76, 1.0, abs(card.x))) * (1.0 - smoothstep(0.79, 0.99, y));
		float fringe = 1.0 - smoothstep(0.08, 0.61, heat);
		glow = vec3(0.30, 0.037, 0.004) * fringe * a;
		a *= (1.0 - 0.57 * fringe) * (1.0 - 0.20 * swirl.w);
	} else {
		tint = vec3(1.0, 0.56 + swirl.x * 0.36, 0.19);
		a *= 1.0 - smoothstep(0.0, 0.98, dot(card, card));
	}
	ALBEDO = (OUTPUT_IS_SRGB ? tint : tint * tint) * a + glow;
	ALPHA = a;
}
