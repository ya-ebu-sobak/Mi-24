shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#include "res://arena/dome.gdshaderinc"

uniform bool gold = false;
uniform int number = 1;
uniform bool clouds = false;
varying vec3 body;

const vec3 INK = vec3(0.115, 0.148, 0.17);
const vec3 ALLOY = vec3(0.695, 0.739, 0.767);
const vec3 SLATE = vec3(0.36, 0.41, 0.454);
const vec3 PALE = vec3(0.85, 0.849, 0.80);

void vertex() {
	body = VERTEX;
	// На дополнительных силуэтах подгоняем общую разметку по размаху
	// крыла, размеру киля и положению стекла. Геометрия не меняется.
	if (UV2.y > 0.5) {
		bool club = UV2.y > 1.5;
		int layer = int(UV2.x + 0.5);
		if (layer == 0 && club) {
			body.y += 0.259 * smoothstep(1.14, 3.54, VERTEX.z);
		} else if (layer == 1) {
			body.yz = UV;
		} else if (layer == 2 || layer == 3) {
			body.x *= club ? 0.6816 : 0.963;
			body.z += club ? 1.22 : 0.72;
		} else if (layer == 4 || layer == 5) {
			body.x *= club ? 1.11 : 0.91;
		} else if (layer == 6 || layer == 7) {
			vec2 center = club ? vec2(1.30, 4.237) : vec2(1.03, 4.085);
			body.yz = (body.yz - center) * (club ? 1.38 : 1.135) + vec2(1.785, 4.14);
		}
	}
}

// Толщина в метрах. Далёкие заклёпки и швы плавно исчезают.
float line(float d, float half_width, float pixel) {
	float aa = max(0.0001, pixel);
	return clamp((half_width - abs(d)) / aa + 0.5, 0.0, 1.0) * min(1.0, 2.0 * half_width / aa);
}

float seam(float d, float pixel) {
	return 0.49 * line(d, 0.010, pixel) - 0.25 * line(d - 0.019, 0.007, pixel);
}

float rivets(float d, float along, float pixel) {
	vec2 p = vec2(abs(d) - 0.047, mod(along, 0.132) - 0.066);
	return 0.56 * line(length(p), 0.009, pixel) - 0.29 * line(length(p + vec2(0.007)), 0.005, pixel);
}

float outline(vec2 p, vec2 size, float r) {
	vec2 q = abs(p) - size + r;
	return length(max(q, vec2(0.0))) + min(0.0, max(q.x, q.y)) - r;
}

// Номер на киле и левом крыле. Размеры отсчитываем от высоты цифры.
float numeral(vec2 p) {
	vec2 q = p - vec2(0.339, 0.0);
	float zero = abs(outline(p + vec2(0.339, 0.0), vec2(0.219, 0.404), 0.16)) - 0.056;
	float shape;
	if (number == 1) {
		float stem = outline(q - vec2(0.025, 0.0), vec2(0.059, 0.46), 0.001);
		float cap = max(abs(q.y + 0.408 + 0.56 * q.x) - 0.064, abs(q.x + 0.076) - 0.126);
		cap = max(cap, -0.46 - q.y);
		shape = min(stem, cap);
	} else if (number == 4) {
		float top = max(abs(q.x + 0.205 + 0.50 * (q.y - 0.11)) - 0.064, abs(q.y + 0.153) - 0.307);
		float arm = outline(q - vec2(0.016, 0.109), vec2(0.295, 0.055), 0.007);
		float stem = outline(q - vec2(0.157, 0.1), vec2(0.056, 0.36), 0.001);
		shape = min(stem, min(arm, top));
	} else if (number == 2) {
		float arc = abs(outline(q + vec2(0.0, 0.209), vec2(0.219, 0.195), 0.145)) - 0.056;
		arc = max(arc, q.y - (q.x < 0.0 ? -0.215 : -0.098));
		float slope = max(abs(q.x + q.y * 0.93 - 0.121) - 0.079, abs(q.y - 0.128) - 0.248);
		slope = max(slope, abs(q.x) - 0.275);
		float foot = outline(q - vec2(0.007, 0.403), vec2(0.282, 0.057), 0.004);
		shape = min(arc, min(slope, foot));
	} else {
		vec2 half_digit = vec2(q.x, abs(q.y) - 0.202);
		float arc = abs(outline(half_digit, vec2(0.219, 0.202), 0.146)) - 0.056;
		shape = max(arc, min(-q.x - 0.056, 0.248 - abs(q.y)));
	}
	return min(zero, shape);
}

void fragment() {
	vec3 team = gold ? vec3(0.774, 0.48, 0.168) : vec3(0.087, 0.422, 0.624);
	vec3 paint = ALLOY;
	float metal = 0.23;
	float rough = 0.558;
	float reflectivity = 0.052;
	vec3 ray = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
	vec3 reflected = mix(vec3(0.24, 0.31, 0.327), vec3(0.71, 0.796, 0.882), smoothstep(-0.11, 0.12, ray.y));
	reflected = mix(reflected, vec3(0.20, 0.37, 0.538), smoothstep(0.0, 0.79, ray.y));
	int tag = int(UV2.x + 0.5);
	float x = abs(body.x);
	float y = body.y;
	float z = body.z;
	vec3 px = max(fwidth(body), vec3(0.0001));
	float pixel = max(max(px.x, px.y), px.z);
	float wear = 0.0;
	vec2 brushing = vec2(z, (UV.x * 5.1));
	if (tag == 0) {
		float angle = min(UV.x, 1.0 - UV.x) * 2.0;
		float trim = y - 0.21 - z * 0.048;
		paint = mix(SLATE, ALLOY, smoothstep(-0.60, 0.38, y));
		paint = mix(paint, SLATE, smoothstep(0.36, 0.57, trim));
		paint = mix(paint, INK, 0.63 * smoothstep(0.65, 0.92, angle));
		paint = mix(paint, INK, smoothstep(0.13, 0.25, trim) * (1.0 - smoothstep(-4.24, -3.66, z)));
		paint = mix(paint, team, line(trim, 0.086, px.y));
		paint = mix(paint, INK, line(trim - 0.123, 0.019, px.y));
		float ring = mod(z + 0.49, 1.27) - 0.635;
		float join = (angle - 0.62) * 2.0;
		wear = seam(ring, px.z) + seam(join, pixel);
		if (!simple) {
			wear += rivets(ring, angle * 2.4, pixel);
		}
		if (z > 4.34) {
			float steel = smoothstep(4.48 - px.z, 4.48 + px.z, z);
			paint = mix(paint, mix(vec3(0.31, 0.30, 0.285), SLATE, smoothstep(4.57, 5.15, z)), steel);
			metal += 0.24 * steel;
			float split = mod(UV.x * 3.0, 0.1875) - 0.09375;
			wear = seam(z - 4.63, px.z) + 0.78 * seam(split, pixel);
		}
	} else if (tag == 1) {
		// Линии стыков следуют изгибу фонаря.
		float rail = y - 0.560 - (z + 3.83) * 0.040;
		float front = z + 2.82 - (y - 0.52) * 0.38;
		float rear = z + 0.51 + (y - 0.66) * 0.44;
		float edge = min(min(rail, abs(front) - 0.034), min(-rear, z + 4.04));
		float glass = smoothstep(-pixel * 0.5, pixel * 0.5, edge);
		float rim = line(edge + 0.041, 0.048, pixel);
		paint = mix(SLATE, INK, rim);
		paint = mix(paint, INK, 1.0 - smoothstep(-4.0, -3.73, z));
		paint = mix(paint, ALLOY, 0.57 * line(rail + 0.051, 0.022, pixel) * (1.0 - smoothstep(0.0, 0.03, rear)));
		paint = mix(paint, vec3(0.034, 0.108, 0.145), glass);
		rough = mix(0.523, 0.167, glass);
		metal = mix(0.31, 0.03, glass);
		if (clouds) {
			vec3 sky = dome(ray);
			reflected = mix(vec3(0.122, 0.196, 0.20), sky, smoothstep(-0.051, 0.02, ray.y));
		}
		float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
		reflectivity = mix(0.068, 0.301 + fresnel * 0.54, glass);
		wear = 0.59 * line(edge + 0.008, 0.013, pixel);
		if (!simple && rear < 0.0 && rail < 0.0) {
			wear += rivets(rail, z, pixel);
		}
	} else if (tag < 8) {
		bool fin = tag >= 6;
		bool wing = tag <= 3;
		float w = fin ? y : x;
		float tip = wing ? 4.42 : (fin ? 2.44 : 1.88);
		float chord = UV.x;
		float extent = UV.y;
		float joint = (chord - (fin ? 0.835 : 0.765)) * extent;
		float leading = (chord - 0.136) * extent;
		float lateral = fin ? px.y : px.x;
		brushing = vec2(w, z);
		paint = mix(ALLOY, SLATE, 0.182 + 0.266 * smoothstep(-pixel, pixel, joint));
		paint = mix(paint, SLATE, 1.0 - smoothstep(-pixel, pixel, leading));
		paint = mix(paint, team, smoothstep(-lateral, lateral, w - tip));
		paint = mix(paint, INK, line(w - tip + 0.081, 0.047, lateral));
		paint = mix(paint, PALE, line(w - tip + 0.156, 0.02, lateral));
		wear = seam(leading, pixel) + 1.22 * seam(joint, pixel);
		if (wing) {
			float plate = mod(x - 0.08, 1.38) - 0.69;
			wear += seam(plate, lateral);
			if (!simple) {
				wear += rivets(plate, z, pixel) + rivets(joint, x, pixel);
			}
			if (tag == 2 && body.x < 0.0) {
				float spacing = UV2.y > 1.5 ? 1.32 : 1.12;
				vec2 p = vec2((body.x + 2.84) * spacing, z - 0.804) / 1.015;
				paint = mix(paint, INK, 1.0 - smoothstep(-pixel * 0.5, pixel * 0.5, numeral(p)));
			}
		} else if (fin) {
			// У пары килей номер виден только снаружи.
			bool twin = UV2.y > 0.5 && UV2.y < 1.5;
			if (!twin || (tag == 6) == (body.x < 0.0)) {
				vec2 p = vec2((z - 4.14) * (tag == 6 ? 1.0 : -1.0), 1.785 - y) / 0.712;
				paint = mix(paint, INK, 1.0 - smoothstep(-pixel * 0.55, pixel * 0.55, numeral(p)));
			}
			wear += seam(y - 1.24, lateral);
		}
		paint *= 0.68 + 0.32 * smoothstep(wing ? 0.84 : 0.58, wing ? 1.34 : 1.06, w);
	} else {
		paint = tag == 8 ? vec3(0.145, 0.139, 0.134) : vec3(0.045, 0.039, 0.037);
		reflectivity = 0.001;
		metal = 0.06;
		rough = 0.76;
	}
	if (clouds && !simple && tag < 8 && tag != 1) {
		float brush = grain4(brushing * vec2(2.2, 50.0)).g - 0.5;
		wear += 0.071 * brush;
		rough += 0.084 * brush;
	}
	float pigment = clamp(1.0 - paint.r * 1.35, 0.0, 1.0);
	if (tag != 1 && tag < 8) {
		rough += 0.12 * pigment;
		metal -= 0.087 * pigment;
		reflectivity *= 1.0 - 0.70 * pigment;
	}
	paint *= 1.0 - clamp(wear, -0.40, 0.78);
	ALBEDO = palette(paint);
	EMISSION = palette(reflected) * (compat ? sqrt(reflectivity) * 0.66 : reflectivity);
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = 0.39;
}
