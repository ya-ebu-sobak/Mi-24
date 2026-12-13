shader_type spatial;
render_mode cull_disabled, unshaded, shadows_disabled;

uniform vec3 graphite : source_color = vec3(0.215, 0.286, 0.325);
#include "lining.gdshaderinc"

varying vec3 local_pos;
varying vec3 local_normal;
varying vec3 eye;

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
	eye = (CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz) * mat3(MODEL_MATRIX);
}

void fragment() {
	vec3 p = local_pos;
	vec3 n = abs(local_normal);
	vec3 delta = p - vec3(-0.4146, 0.0517, 3.5908);
	vec3 normal = vec3(0.294, 0.0, -0.956);
	vec3 paint;
	if (abs(dot(delta, normal)) < 0.0018 && dot(local_normal, normal) > 0.985
			&& abs(delta.y) < 0.057 && abs(delta.x) < 0.074) {
		vec3 axis = vec3(-0.956, 0.0, -0.294);
		vec3 v = normalize(eye - p);
		paint = mirror_finish(vec2(dot(delta, axis), delta.y), vec2(dot(v, axis), v.y - 0.23));
	} else {
		// Предусмотрено только для внутренней поверхности двери. Остекление отдельно.
		float depth = dot(p, vec3(0.90, -0.42, -0.135));
		float h = p.y + 0.154 + 0.319 * (p.z - 3.33);
		bool back = abs(depth + 0.835) < 0.008 && p.z < 3.362;
		bool front = abs(depth + 0.789) < 0.003 && p.z > 3.405;
		if (n.x > 0.8 && n.z < 0.33 && (back || front)) {
			if (front) {
				h -= 0.033;
			}
			if (h >= -0.027) {
				paint = sill_finish(p, n, h);
			} else if (front) {
				paint = inset(vec2(p.z - 3.544, (p.y + 0.355) * 1.1), vec2(0.112, 0.107));
			} else {
				paint = inset(vec2(p.z - 3.18, (p.y + 0.322) * 1.1), vec2(0.148, 0.135));
			}
		} else {
			paint = mix(seal, graphite, 0.19 + 0.35 * n.x + 0.45 * n.y);
			if (p.y < -0.16 && depth > -0.777) {
				paint = mix(seal * 0.74, steel, 0.16 + 0.43 * n.y);
			}
		}
		// Верхний кант кармана на двери повторяет изгиб исходных граней.
		if (p.z > 3.038 && p.z < 3.349 && p.y < -0.094 && p.y > -0.314 && depth > -0.833 && depth < -0.772) {
			float lip = p.y + 0.217 - 0.33 * max(3.185 - p.z, 0.0) - 1.20 * max(3.104 - p.z, 0.0)
				- 1.12 * max(p.z - 3.271, 0.0);
			paint = mix(seal, graphite, 0.38 + 0.56 * n.x);
			paint *= 0.7 + 0.3 * smoothstep(0.0, 0.004, abs(lip + 0.018));
			if (lip > -0.015) {
				paint = mix(seal, steel, 0.26 + 0.2 * smoothstep(-0.015, -0.002, lip));
			}
			if (abs(lip + 0.01) < 0.0011 && mod(p.z, 0.007) < 0.004) {
				paint = steel;
			}
			paint = fastener(paint, vec2(abs(p.z - 3.185) - 0.065, lip + 0.033));
		}
		vec2 cell = floor(vec2(p.z + p.x * 0.28, p.y) * 937.0);
		paint *= 0.957 + 0.086 * fract(52.982 * fract(dot(cell, vec2(0.06711, 0.00584))));
	}
	ALBEDO = paint;
}
