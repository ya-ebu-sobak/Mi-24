shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#include "res://arena/dome.gdshaderinc"

uniform bool gold = false;
uniform int number = 1;
uniform bool clouds = false;
varying vec3 body;
#include "res://arena/finish.gdshaderinc"

const vec3 INK = vec3(0.115, 0.148, 0.17);
const vec3 ALLOY = vec3(0.707, 0.749, 0.773);
const vec3 SLATE = vec3(0.345, 0.41, 0.464);
const vec3 PALE = vec3(0.87, 0.877, 0.866);

void vertex() {
	body = VERTEX;
}

// Рамки и окна вырезаны окраской на самом эллиптическом корпусе.
float glazing(vec3 p) {
	float side = abs(p.x);
	float front = max(p.z + 1.565 + 0.15 * p.y, p.y - 0.943);
	front = max(front, -(p.y + 0.228) + 0.107 * (p.z + 3.5));
	front = max(front, 0.041 - side);
	front = max(front, 0.054 - abs(p.z + 2.833 + p.y * 0.46));
	float cabin = outline(vec2(p.z + 0.742, p.y - 0.406), vec2(0.662, 0.438), 0.135);
	float back = outline(vec2(p.z - 0.424, p.y - 0.437), vec2(0.371, 0.389), 0.117);
	back = max(back, p.z + 0.45 * p.y - 1.083);
	return min(front, min(cabin, back));
}

void fragment() {
	vec3 team = gold ? vec3(0.797, 0.48, 0.155) : vec3(0.082, 0.412, 0.632);
	vec3 ray = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
	vec3 reflected = mix(vec3(0.21, 0.29, 0.304), vec3(0.69, 0.784, 0.854), smoothstep(-0.13, 0.16, ray.y));
	reflected = mix(reflected, vec3(0.221, 0.371, 0.538), smoothstep(0.0, 0.76, ray.y));
	vec3 paint = SLATE;
	float rough = 0.529;
	float metal = 0.22;
	float reflection = 0.043;
	vec3 px = max(fwidth(body), vec3(0.0001));
	float pixel = max(px.x, max(px.y, px.z));
	float x = abs(body.x);
	float y = body.y;
	float z = body.z;
	float wear = 0.0;
	float glass = 0.0;
	int tag = int(UV2.x + 0.5);
	if (tag == 10) {
		float angle = min(UV.x, 1.0 - UV.x) * 2.0;
		float stripe = y + 0.416 - z * 0.038 - smoothstep(0.24, 2.63, z) * 0.346;
		paint = mix(SLATE, ALLOY, smoothstep(-1.07, 0.47, y));
		paint = mix(paint, INK, 1.0 - smoothstep(-1.08, -0.69, y));
		paint = mix(paint, team, line(stripe, 0.179, px.y));
		paint = mix(paint, PALE, line(stripe + 0.24, 0.022, px.y));
		paint = mix(paint, SLATE, smoothstep(0.78, 1.25, y));
		float aft = z + 0.086 * y - 0.948;
		float cargo = outline(vec2(z + 0.284, y - 0.127), vec2(1.219, 0.821), 0.133);
		float seam_d = min(abs(aft), abs(z + 1.554 + y * 0.15));
		wear = seam(seam_d, px.z) + seam((angle - 0.765) * 3.15, pixel);
		wear += smoothstep(0.15, 0.68, x) * (seam(cargo, pixel) + 0.81 * seam(z + 2.816 + 0.46 * y, pixel));
		if (!simple) {
			wear += rivets(seam_d, angle * 3.09, pixel);
		}
		vec2 q = vec2((1.355 - z) * sign(body.x), 0.427 - y) / 0.58;
		paint = mix(paint, INK, 1.0 - smoothstep(-pixel * 0.62, pixel * 0.62, numeral(q)));
		float edge = glazing(body);
		float trim = 1.0 - smoothstep(-pixel, pixel, edge - 0.047);
		glass = 1.0 - smoothstep(-pixel * 0.53, pixel * 0.53, edge);
		paint = mix(paint, INK, trim);
		paint = mix(paint, vec3(0.036, 0.10, 0.148), glass);
		rough = mix(rough, 0.157, glass);
		metal = mix(metal, 0.027, glass);
		if (clouds && glass > 0.0) {
			vec3 sky = dome(ray);
			vec3 view = mix(vec3(0.087, 0.165, 0.19), sky, smoothstep(-0.056, 0.022, ray.y));
			reflected = mix(reflected, view, glass);
		}
		float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
		reflection = mix(reflection, 0.191 + 0.47 * fresnel, glass);
		wear = mix(wear, 0.65 * line(edge - 0.015, 0.012, pixel), trim);
	} else if (tag == 11) {
		paint = mix(SLATE, ALLOY, smoothstep(0.89, 1.51, y));
		paint = mix(paint, team, line(y - 1.144 + z * 0.017, 0.065, px.y));
		paint = mix(paint, SLATE, smoothstep(0.0, 0.088, y - 1.432));
		paint = mix(paint, INK, 0.66 * smoothstep(0.64, 1.21, z));
		paint = mix(paint, INK, 0.61 * (1.0 - smoothstep(0.45, 0.79, length(body.xz + vec2(0, 0.731)))));
		wear = seam(z + 1.48, px.z) + seam(z - 0.396, px.z) + seam(y - 1.372, px.y);
		if (!simple) {
			wear += rivets(z - 0.396, UV.x * 3.98, pixel);
		}
	} else if (tag == 12) {
		paint = mix(ALLOY, SLATE, 1.0 - smoothstep(0.12, 0.65, y));
		paint = mix(paint, team, line(y - 0.142 * z + 0.03, 0.155, px.y));
		paint = mix(paint, INK, line(y - 0.142 * z - 0.162, 0.02, px.y));
		wear = seam(z - 2.86, px.z) + seam(z - 4.36, px.z);
	} else if (tag == 13) {
		paint = mix(ALLOY, team, smoothstep(1.49 - pixel, 1.49 + pixel, y - 0.20 * UV.y));
		float radius = length(UV);
		paint = mix(paint, INK, 1.0 - smoothstep(0.795, 0.837, radius));
		paint = mix(paint, PALE, 0.76 * line(radius - 0.854, 0.017, pixel));
		paint = mix(paint, SLATE, 1.0 - smoothstep(0.46, 0.93, y));
		wear = seam(y - 0.935, px.y);
	} else if (tag == 14) {
		paint = mix(INK, SLATE, smoothstep(1.936, 2.40, y));
		paint = mix(paint, ALLOY, line(y - 1.83, 0.058, px.y));
		paint = mix(paint, team, smoothstep(2.408, 2.452, y));
		metal = 0.42;
	} else if (tag == 15) {
		paint = mix(INK, SLATE, smoothstep(-1.63, -1.1, y));
		paint = mix(paint, ALLOY, smoothstep(1.389, 1.49, z));
		metal = 0.29;
		reflection = 0.014;
	} else if (tag == 4 || tag == 5) {
		paint = mix(ALLOY, team, smoothstep(1.18 - px.x, 1.18 + px.x, x));
		paint = mix(paint, INK, line(x - 1.107, 0.035, px.x));
		wear = seam((UV.x - 0.708) * UV.y, pixel);
	}
	if (clouds && !simple && tag >= 10 && tag <= 12 && glass < 0.1) {
		float brush = grain4(vec2(z * 2.1, UV.x * 239.0)).g - 0.5;
		rough += 0.09 * brush;
		wear += 0.054 * brush;
	}
	paint *= 1.0 - clamp(wear, -0.4, 0.78);
	ALBEDO = palette(paint);
	EMISSION = palette(reflected) * (compat ? sqrt(reflection) * 0.66 : reflection);
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = 0.39;
}
