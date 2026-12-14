shader_type spatial;
render_mode specular_schlick_ggx;

// Номера участков соответствуют Coachwork.Part. Размеры в локальных метрах.

uniform float turn;
varying vec3 local;
varying vec3 facing;
varying vec2 wheel;

const vec3 ink = vec3(0.085, 0.106, 0.132);
const vec3 light = vec3(0.868, 0.895, 0.886);
const vec3 red = vec3(0.691, 0.123, 0.074);
const vec3 amber = vec3(0.969, 0.560, 0.131);

void vertex() {
	local = VERTEX;
	facing = NORMAL;
	wheel = UV;
	if (UV2.x == 5.0 || UV2.x == 6.0) {
		vec2 a = vec2(cos(turn), sin(turn));
		wheel = mat2(vec2(a.x, -a.y), vec2(a.y, a.x)) * UV;
	}
}

float panel(vec2 p, vec2 half_size, float corner) {
	vec2 v = abs(p) - half_size + corner;
	return min(max(v.x, v.y), 0.0) + length(max(v, 0.0)) - corner;
}

float fill(float d, float aa) {
	return 1.0 - smoothstep(-aa, aa, d);
}

float rule(float d, float width, float aa) {
	return clamp((width - abs(d)) / (aa * 2.0) + 0.5, 0.0, min(1.0, width / aa));
}

void joint(inout vec3 paint, float d, float aa) {
	paint *= 1.0 + rule(d + 0.012, 0.008, aa) * 0.109 - rule(d, 0.006, aa) * 0.66;
}

float band(float x, float period) {
	return mod(x + 0.5 * period, period) - 0.5 * period;
}

void fragment() {
	int part = int(UV2.x + 0.5);
	vec3 p = local;
	vec3 paint = COLOR.rgb;
	float aa = max(0.001, length(fwidth(p)) * 0.407);
	float raa = max(0.002, length(fwidth(wheel)) * 0.414);
	float emit = 0.0;
	float metal = 0.11;
	float rough = 0.46;
	float pane = 3.0;
	float bright = 0.0;
	if (part >= 1 && part <= 3) {
		bool bus = part == 1;
		bool van = part == 2;
		bool side = abs(facing.x) > abs(facing.z);
		bool nose = facing.z < 0.0 && !side;
		float z = p.z;
		float x = abs(p.x);
		float y = p.y;
		vec2 end = vec2(x, y);
		float skirt = bus ? 0.438 : 0.398;
		paint = mix(paint, ink * 1.42, fill(y - skirt, aa));
		if (bus) {
			float level = y - 0.128 * smoothstep(0.05, 2.85, z);
			paint = mix(paint, vec3(0.10, 0.503, 0.504), fill(abs(level - 0.741) - 0.303, aa));
			paint = mix(paint, vec3(0.055, 0.313, 0.357), fill(abs(level - 0.557) - 0.119, aa));
			paint = mix(paint, vec3(0.919, 0.681, 0.338), rule(level - 0.985, 0.021, aa));
			if (side) {
				pane = panel(vec2(z + 0.031, y - 1.787), vec2(2.884, 0.599), 0.084);
				float split = z < -2.30 ? 1.0 : abs(band(z + 1.614, 1.162));
				paint = mix(paint, ink * 0.68, fill(pane, aa));
				pane = max(pane, 0.009 - split);
				if (p.x > 0.0) {
					if (abs(z + 1.005) < 0.571) pane = 2.0;
					float door = panel(vec2(z + 1.005, y - 1.353), vec2(0.494, 1.015), 0.044);
					paint = mix(paint, ink, fill(door, aa));
					if (door < 0.0) {
						pane = panel(vec2(z + 1.005, y - 1.464), vec2(0.464, 0.856), 0.067);
						pane = max(pane, 0.021 - abs(z + 1.005));
					}
				}
				float line = panel(vec2(z - 0.372, y - 0.733), vec2(0.886, 0.288), 0.023);
				joint(paint, line, aa);
				paint = mix(paint, ink, fill(panel(vec2(z - 0.387, y - 0.923), vec2(0.10, 0.02), 0.018), aa));
			} else {
				pane = panel(vec2(x, y - 1.765), vec2(0.922, nose ? 0.616 : 0.551), 0.105);
			}
		} else if (van) {
			if (side) {
				float slope = z + 1.916 - (y - 1.244) * 0.84;
				pane = max(panel(vec2(z + 1.158, y - 1.618), vec2(0.815, 0.368), 0.074), -slope);
				float cab = panel(vec2(z + 1.042, y - 1.24), vec2(0.785, 0.819), 0.076);
				joint(paint, max(max(cab, -slope - 0.078), 0.516 - length(vec2(z + 1.65, y - 0.35))), aa);
				float cargo = panel(vec2(z - 1.104, y - 1.607), vec2(1.231, 0.425), 0.094);
				paint *= 1.0 - 0.067 * fill(cargo, aa) - rule(cargo, 0.013, aa) * 0.171
						+ rule(cargo - 0.016, 0.009, aa) * 0.107;
				float sash = y - (0.715 + 0.273 * smoothstep(-0.18, 2.13, z));
				paint = mix(paint, vec3(0.915, 0.847, 0.691), fill(abs(sash) - 0.07, aa));
				paint *= 1.0 - rule(sash + 0.128, 0.021, aa) * 0.48;
				paint *= 1.0 - 0.063 * fill(0.91 - y, aa) * fill(y - 1.142, aa);
				joint(paint, panel(vec2(z - 0.538, y - 1.24), vec2(0.735, 0.819), 0.067), aa);
				float handle = min(abs(z + 0.46), abs(z - 0.031));
				paint = mix(paint, ink, fill(panel(vec2(handle, y - 1.124), vec2(0.115, 0.028), 0.018), aa));
				paint = mix(paint, ink * 1.60, fill(panel(vec2(z - 1.858, y - 1.121), vec2(0.574, 0.023), 0.016), aa));
			} else if (nose) {
				pane = panel(vec2(x, y - 1.625), vec2(0.791 - (y - 1.45) * 0.08, 0.337), 0.065);
				if (y < 1.30 && y > 1.0) joint(paint, x - 0.684, aa);
			} else {
				float door = panel(vec2(x, y - 1.298), vec2(0.697, 0.846), 0.049);
				joint(paint, door, aa);
				if (door < 0.0) {
					joint(paint, p.x, aa);
					joint(paint, panel(vec2(x - 0.347, y - 1.685), vec2(0.274, 0.342), 0.038), aa);
				}
			}
		} else {
			if (side) {
				float belt = y - 1.118 + 0.082 * smoothstep(-2.47, -0.85, z);
				paint = mix(paint, ink * 1.361, fill(abs(belt) - 0.109, aa));
				paint = mix(paint, light, rule(belt - 0.065, 0.012, aa));
				pane = panel(vec2(z + 1.965, y - 1.846), vec2(0.737, 0.422), 0.076);
				pane = max(pane, 0.023 - abs(z + 1.591));
				joint(paint, panel(vec2(z + 1.956, y - 1.644), vec2(0.818, 0.715), 0.052), aa);
				paint = mix(paint, ink, fill(panel(vec2(z + 1.312, y - 1.322), vec2(0.119, 0.033), 0.024), aa));
			} else {
				pane = panel(vec2(x, y - 1.847), vec2(nose ? 0.91 : 0.618, nose ? 0.46 : 0.35), 0.066);
			}
		}
		if (side) {
			float marker = panel(vec2(abs(z) - (bus ? 2.764 : (van ? 2.248 : 2.688)), y - 0.488), vec2(0.071, 0.028), 0.018);
			paint = mix(paint, amber, fill(marker, aa));
			emit = fill(marker, aa) * 0.20;
		} else if (nose && y < (part == 3 ? 1.29 : 1.022)) {
			float grille_y = part == 3 ? 0.891 : (bus ? 0.706 : 0.733);
			float dip = y - grille_y;
			float panel_w = (bus ? 0.481 : 0.504) + dip * (bus ? -0.09 : 0.15);
			float d = panel(vec2(x, dip), vec2(panel_w, part == 3 ? 0.312 : 0.176), 0.061);
			float slat = rule(band(dip, bus ? 0.042 : 0.069), 0.009, aa);
			if (part == 3) slat *= 1.0 - 0.61 * rule(band(x, 0.198), 0.006, aa);
			paint = mix(paint, ink * (0.78 + 1.64 * slat), fill(d, aa));
			paint = mix(paint, light, rule(d, 0.008, aa) * 0.79);
			paint = mix(paint, ink * 0.82, fill(panel(vec2(x, y - 0.354), vec2(0.632, 0.071), 0.021), aa));
			vec2 lamp = vec2(x - (van ? 0.69 : 0.74), y - (part == 3 ? 0.692 : 0.806) - (x - 0.74) * 0.256);
			float lens = panel(lamp, vec2(van ? 0.141 : 0.176, bus ? 0.08 : 0.108), 0.035);
			paint = mix(paint, ink, fill(lens, aa));
			bright = fill(lens + 0.028, aa);
			vec3 beam = mix(light * 0.46, light, smoothstep(-0.047, 0.024, lamp.y));
			beam = mix(beam, ink, rule(lamp.x + 0.016, 0.006, aa));
			beam += vec3(0.27) * fill(length(lamp + vec2(0.078, 0.0)) - 0.046, aa);
			paint = mix(paint, lamp.x > 0.089 ? amber : beam, bright);
		} else if (!side && !nose && part != 3) {
			float dy = y - (van ? 1.114 : 0.842);
			float h = van ? 0.435 : 0.298;
			float d = panel(vec2(x - (van ? 0.769 : 0.824), dy), vec2(0.087, h), 0.039);
			paint = mix(paint, ink, fill(d, aa));
			bright = fill(d + 0.014, aa);
			vec3 stop = dy > h * 0.53 ? amber : (abs(dy) < 0.054 ? light : red);
			paint = mix(paint, stop * (1.0 - 0.20 * rule(band(dy, 0.032), 0.004, aa)), bright);
			paint = mix(paint, red, fill(panel(vec2(x, y - (bus ? 2.404 : 2.190)), vec2(0.217, 0.034), 0.016), aa));
			if (bus) {
				joint(paint, panel(vec2(x, y - 0.805), vec2(0.677, 0.326), 0.042), aa);
				float vent = panel(vec2(x, y - 0.833), vec2(0.533, 0.177), 0.042);
				paint = mix(paint, ink, fill(vent, aa) * rule(band(y, 0.046), 0.014, aa));
			}
		}
		if (facing.y > 0.95) {
			paint *= 1.0 - 0.113 * rule(band(p.x, 0.203), 0.012, aa);
		}
		if (pane < aa + 0.042) {
			paint = mix(paint, ink * 0.72, fill(pane, aa));
			float glass = fill(pane + 0.036, aa);
			// Небольшая кривизна окна. Блик следует за наблюдателем.
			float crown = side ? 0.286 * sin(5.407 * (z + 1.614)) : p.x;
			vec3 n = normalize(NORMAL + vec3(crown * 0.038, (y - 1.674) * 0.133, 0.0));
			vec3 r = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, n);
			float horizon = r.y + 0.032 * sin(r.x * 26.0) + 0.023 * sin(r.z * 35.0) + 0.005 * sin((r.x + r.z) * 149.0);
			float sky = smoothstep(-0.109, -0.087, horizon);
			vec3 tint = mix(vec3(0.082, 0.121, 0.158), vec3(0.293, 0.406, 0.502), sky);
			tint *= 1.0 - 0.48 * smoothstep(-0.12, 0.41, horizon);
			tint += vec3(0.049, 0.069, 0.072) * smoothstep(-0.53, -0.108, horizon);
			tint += vec3(0.087, 0.098, 0.113) * rule(pane + 0.070, 0.006, aa);
			tint *= 1.0 - 0.16 * smoothstep(bus ? 2.043 : 1.86, bus ? 2.27 : 2.12, y);
			if (bus && side && (p.x < 0.0 ? z > -1.61 : z > -0.44)) {
				tint *= 1.0 - 0.52 * rule(y - 2.103, 0.011, aa);
			}
			if (nose) {
				float dx = p.x - sign(p.x) * 0.38;
				float dy = y - (bus ? 1.276 : (van ? 1.384 : 1.488));
				float blade = rule(dy - dx * 0.136, 0.013, aa) * fill(abs(dx) - 0.334, aa);
				float arm = rule(dy + dx * 0.268 + 0.012, 0.009, aa) * fill(abs(dx - 0.116) - 0.134, aa);
				tint = mix(tint, ink * 0.37, max(blade, arm));
			}
			paint = mix(paint, tint, glass);
			metal = mix(metal, 0.412, glass);
			rough = mix(rough, 0.184, glass);
			emit += glass * (OUTPUT_IS_SRGB ? 0.23 : 0.47);
		}
		emit += bright * 0.34;
		rough = mix(rough, 0.242, bright);
	} else if (part == 4) {
		if (p.y < 1.0) {
			paint *= 1.0 - 0.43 * smoothstep(0.68, 0.84, p.y);
			float strap = abs(p.z - 0.20) - 0.476;
			paint = mix(paint, ink, rule(strap, 0.039, aa));
			paint = mix(paint, light * 0.66, rule(strap, 0.017, aa));
		} else if (abs(p.x) > 1.01 && abs(facing.x) > 0.91) {
			float z = band(p.z - 1.6705, 0.909);
			float d = panel(vec2(z, p.y - 1.503), vec2(0.429, 0.314), 0.026);
			joint(paint, d, aa);
			float latch = panel(vec2(z, p.y - 1.715), vec2(0.086, 0.037), 0.012);
			paint = mix(paint, ink, fill(latch, aa));
			paint = mix(paint, light * 0.76, fill(latch + 0.019, aa));
			paint = mix(paint, amber, rule(p.y - 1.271, 0.03, aa));
			paint *= 1.0 - 0.32 * smoothstep(1.791, 1.868, p.y);
		} else if (p.z > 2.988) {
			float sill = panel(vec2(p.x, p.y - 1.368), vec2(0.582, 0.131), 0.037);
			joint(paint, sill, aa);
			paint = mix(paint, red, fill(panel(vec2(abs(p.x) - 0.851, p.y - 1.483), vec2(0.138, 0.061), 0.018), aa));
			paint = mix(paint, amber, rule(p.y - 1.245, 0.032, aa));
		} else {
			paint *= 0.65 + 0.13 * rule(band(p.x, 0.127), 0.026, aa);
		}
	} else if (part == 5 || part == 6) {
		float radius = length(wheel);
		if (part == 5) {
			float grooves = rule(radius - 0.889, 0.011, raa) + rule(radius - 0.698, 0.007, raa);
			paint *= 1.0 + 0.48 * grooves - 0.27 * rule(radius - 0.75, 0.042, raa);
			rough = 0.871;
			metal = 0.0;
		} else {
			float angle = atan(wheel.y, wheel.x + 0.00001);
			float gap = length(vec2(band(angle, 0.785398) * 0.431, radius - 0.423)) - 0.066;
			float pin = length(vec2(band(angle, 1.047198) * 0.229, radius - 0.229)) - 0.034;
			paint *= 1.0 - 0.359 * fill(radius - 0.493, raa) + 0.28 * fill(radius - 0.302, raa);
			paint = mix(paint, ink, fill(gap, raa));
			paint = mix(paint, light, fill(pin, raa));
			paint = mix(paint, ink * 1.55, fill(radius - 0.153, raa));
			paint = mix(paint, light, rule(radius - 0.536, 0.018, raa));
			metal = 0.53;
			rough = 0.289;
		}
	} else if (part == 7) {
		metal = 0.70;
		rough = 0.23;
	} else if (part == 8) {
		emit = 0.47;
	} else if (part == 9) {
		float grate = panel(vec2(p.x, p.z - 1.491), vec2(0.437, 0.456), 0.081);
		paint = mix(paint, ink * (1.0 + rule(band(p.z, 0.068), 0.012, aa) * 2.18), fill(grate, aa));
	}
	paint *= mix(0.52, 1.0, smoothstep(0.01, 0.86, p.y));
	if (part >= 1 && part <= 4) {
		paint *= 0.91 + 0.09 * smoothstep(0.65, 1.52, p.y);
		paint *= 1.0 - 0.087 * fill(abs(p.y - 0.44) - 0.042, aa);
	}
	ALBEDO = OUTPUT_IS_SRGB ? paint : pow(max(paint, vec3(0.0)), vec3(2.2));
	ROUGHNESS = rough;
	METALLIC = metal;
	EMISSION = ALBEDO * emit;
}
