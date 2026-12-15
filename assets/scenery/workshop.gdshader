shader_type spatial;

// Масштаб панелей и окон задают размеры исходной коробки.
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform vec3 paint;
varying vec2 site;
varying flat vec4 face;

void vertex() {
	vec3 size = 2.0 * abs(VERTEX);
	if (abs(NORMAL.y) > 0.5) {
		site = VERTEX.xz;
		face = vec4(size.x, size.z, size.y, NORMAL.y > 0.5 ? 2.0 : -1.0);
	} else {
		site = vec2(VERTEX.x * NORMAL.z - VERTEX.z * NORMAL.x, VERTEX.y + 0.5 * size.y);
		face = vec4(abs(NORMAL.x) > 0.5 ? size.z : size.x, size.y, size.x, abs(NORMAL.z));
	}
}

// Координаты в метрах. Тонкие швы и переплёты занимают долю пикселя.
float bar(float d, float radius, float pixel) {
	return clamp((radius - abs(d)) / pixel + 0.5, 0.0, min(1.0, 2.0 * radius / pixel));
}

float panel(vec2 p, vec2 extent, vec2 pixel) {
	return bar(p.x, extent.x, pixel.x) * bar(p.y, extent.y, pixel.y);
}

vec3 glazing(vec3 wall, vec2 p, vec2 extent, vec2 pixel, float hue) {
	float reveal = panel(p + vec2(0.018, 0.077), extent + 0.145, pixel);
	float rim = panel(p, extent + 0.081, pixel);
	float pane = panel(p, extent, pixel);
	float bars = max(bar(p.x, 0.038, pixel.x), bar(p.y - extent.y * 0.33, 0.035, pixel.y));
	float sky = smoothstep(-extent.y, extent.y, p.y);
	vec3 glass = mix(vec3(0.088, 0.171, 0.219), vec3(0.442, 0.619, 0.707), sky);
	glass *= 0.76 + 0.32 * hue;
	vec3 frame = vec3(0.707, 0.686, 0.591);
	vec3 color = mix(wall, wall * 0.49, reveal);
	color = mix(color, frame, rim);
	return mix(color, mix(glass, frame * 0.79, bars), pane);
}

vec3 entry(vec3 wall, vec2 p, vec2 pixel) {
	vec3 tint = mix(wall, vec3(0.176, 0.194, 0.198), panel(p, vec2(0.58, 1.19), pixel));
	vec3 leaf = paint * vec3(0.63, 0.73, 0.79);
	leaf = mix(leaf, vec3(0.235, 0.392, 0.49), panel(p - vec2(0.0, 0.584), vec2(0.329, 0.298), pixel));
	leaf = mix(leaf, vec3(0.927, 0.796, 0.451), panel(p + vec2(0.334, 0.075), vec2(0.094, 0.038), pixel));
	return mix(tint, leaf, panel(p, vec2(0.491, 1.10), pixel));
}

void fragment() {
	vec2 p = site;
	vec2 size = face.xy;
	vec2 pixel = max(fwidth(p), vec2(0.001));
	float span = max(pixel.x, pixel.y);
	float detail = 1.0 - smoothstep(0.26, 1.38, span);
	float grit = texture(grain, p * 1.43).r - 0.5;
	float streak = texture(grain, p * vec2(0.154, 0.016)).r - 0.5;
	float stain = texture(grain, p * 0.019).r - 0.5;
	vec3 tint = paint;
	vec3 seam = paint * vec3(0.54, 0.61, 0.69);
	vec3 trim = mix(paint, vec3(0.825, 0.783, 0.668), 0.72);
	float rough = 0.86;
	if (face.w > 1.5) {
		// Фальцевая крыша. Широкие цеха освещены через два ряда фонарей.
		vec2 q = abs(p);
		vec2 edge = 0.5 * size - q;
		float join = bar(fract(p.y / 0.79 + 0.5) - 0.5, 0.031, pixel.y / 0.79);
		float ridge = bar(q.x, 0.28, pixel.x);
		float rim = max(bar(edge.x, 0.146, pixel.x), bar(edge.y, 0.146, pixel.y));
		tint = mix(paint, vec3(0.318, 0.352, 0.368), 0.53);
		tint *= 0.95 + 0.18 * sign(p.x) - 0.33 * join + 0.23 * streak;
		if (face.z > 10.0) {
			tint = mix(tint, vec3(0.084, 0.095, 0.097), panel(p, 0.34 * size, pixel));
			ridge = 0.0;
		}
		tint = mix(tint, trim * 0.85, max(ridge * 0.61, rim));
		if (size.x > 10.0 && size.y > 4.1) {
			float count = floor(size.y / 4.1);
			float run = size.y / count;
			vec2 pane = vec2(q.x - size.x * 0.226, (fract(p.y / run + 0.5 * count) - 0.5) * run);
			vec3 glass = glazing(tint, pane.yx, vec2(0.34 * run, 0.64), pixel.yx, 0.81);
			tint = mix(tint, glass, detail);
		}
		rough = 0.73;
	} else if (face.w >= 0.0) {
		float y = p.y;
		float top = size.y - y;
		float edge = 0.5 * size.x - abs(p.x);
		float bays = max(1.0, floor(size.x / 3.44));
		float bay = size.x / bays;
		float u = (fract(p.x / bay + 0.5 * bays) - 0.5) * bay;
		float ribs = bar(fract(p.x / 0.32) - 0.5, 0.066, pixel.x / 0.32);
		float shade = 1.0 - smoothstep(0.25, 0.83, top);
		tint *= 1.17 + 0.24 * streak - 0.31 * shade - 0.173 * ribs;
		tint = mix(tint, vec3(0.386, 0.372, 0.339) + 0.15 * stain, 1.0 - smoothstep(0.89, 0.98, y));
		tint = mix(tint, seam, bar(y - 0.98, 0.056, pixel.y));
		if (size.x > 3.1) {
			float post = bar(abs(u) - 0.5 * bay, 0.102, pixel.x);
			tint = mix(tint, trim * 0.86, post);
			float glass_y = min(1.82, size.y * 0.32);
			vec2 pane = vec2(u, glass_y - top);
			vec2 half_lite = vec2(bay * 0.315, min(0.73, 0.116 * size.y));
			float hue = fract((floor(p.x / bay + 0.5 * bays) + 0.5) * 0.633);
			vec3 window = glazing(tint, pane, half_lite, pixel, hue);
			if (face.w < 0.5 || size.y > 7.0) {
				tint = mix(tint, window, detail);
			}
			if (face.w > 0.5) {
				// Двустворчатые ворота с заглублённой рамой и верхним остеклением.
				float high = min(size.y - 0.72, 5.49);
				vec2 door = vec2(p.x + 0.28, y - high * 0.5);
				vec2 half_door = vec2(size.x * 0.306, high * 0.5);
				tint = mix(tint, trim, panel(door, half_door + 0.22, pixel));
				tint = mix(tint, seam * 0.52, panel(door, half_door + 0.105, pixel));
				float crease = bar(fract(y * 2.3) - 0.5, 0.059, pixel.y * 2.3);
				vec3 shutter = mix(paint, vec3(0.24, 0.319, 0.315), 0.46);
				shutter *= 1.0 - 0.27 * crease - 0.33 * bar(door.x, 0.067, pixel.x);
				shutter *= 0.74 + 0.26 * smoothstep(0.0, 1.33, high - y);
				vec2 lite = vec2(abs(door.x) - half_door.x * 0.5, y - high + 0.571);
				vec3 glass = glazing(shutter, lite, vec2(half_door.x * 0.39, 0.219), pixel, 0.72);
				tint = mix(tint, mix(shutter, glass, detail), panel(door, half_door, pixel));
				tint = entry(tint, vec2(p.x - size.x * 0.392, y - 1.564), pixel);
			}
		} else if (size.y > 10.0) {
			// Кирпичная кладка и бетонные пояса высокой трубы.
			float course = floor(y * 4.0);
			vec2 brick = vec2(1.9 * p.x + 0.5 * course, y * 4.0);
			float mortar = max(bar(fract(brick.x) - 0.5, 0.028, pixel.x * 1.9),
					bar(fract(brick.y) - 0.5, 0.037, pixel.y * 4.0));
			tint = mix(tint, vec3(0.586, 0.312, 0.233), 0.63);
			tint += 0.115 * mortar;
			tint = mix(tint, trim, bar(fract(top * 0.29) - 0.5, 0.048, pixel.y * 0.29));
		} else if (size.y > 4.0) {
			tint = glazing(tint, vec2(p.x, 1.21 - top), vec2(0.76, 0.58), pixel, 0.84);
			tint = mix(tint, trim, bar(top - 2.01, 0.094, pixel.y));
			if (face.w > 0.5) {
				tint = entry(tint, vec2(p.x, y - 1.564), pixel);
			}
		} else {
			float vent = panel(vec2(p.x, top - 0.98), vec2(0.646, 0.375), pixel);
			float fins = bar(fract(y * 8.0) - 0.5, 0.16, pixel.y * 8.0);
			tint = mix(tint, seam * 0.62 + 0.21 * fins, vent);
		}
		float outer = bar(edge, 0.146, pixel.x);
		tint = mix(tint, trim, outer);
		tint = mix(tint, seam, bar(top, 0.21, pixel.y));
		tint = mix(tint, trim, bar(top - 0.237, 0.054, pixel.y));
		tint *= 0.462 + 0.538 * smoothstep(0.387, 1.112, y);
	}
	tint = clamp(tint * (1.0 + 0.146 * stain + 0.187 * grit), 0.0, 1.0);
	ALBEDO = OUTPUT_IS_SRGB ? tint : tint * tint;
	ROUGHNESS = rough;
}
