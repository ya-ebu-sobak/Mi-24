// Единая палитра проёмов и обивки. Все размеры в локальных метрах модели.
uniform vec3 seal : source_color = vec3(0.092, 0.105, 0.12);
uniform vec3 steel : source_color = vec3(0.45, 0.51, 0.54);
uniform vec3 sky_tint : source_color = vec3(0.58, 0.72, 0.79);

// Декоративный блик на зеркалах следует за головой без дополнительной камеры.
vec3 mirror_finish(vec2 uv, vec2 angle) {
	vec2 d = abs(uv) - vec2(0.0753, 0.0563);
	float bevel = uv.x > 0.0 ? max(d.x + 0.24 * abs(uv.y) - 0.004, d.x + d.y + 0.024) : d.x + d.y + 0.011;
	float edge = max(max(d.x, d.y), bevel * 0.77);
	vec3 rim = mix(seal, steel, 0.42 * smoothstep(-0.05, 0.05, uv.y));
	rim = mix(rim, steel, 0.58 * (1.0 - smoothstep(0.0001, 0.001, abs(edge + 0.002))));
	rim = mix(rim, seal * 0.43, smoothstep(-0.0044, -0.0032, edge) - smoothstep(-0.0032, -0.0022, edge));
	vec2 q = uv + angle * vec2(0.054, 0.039);
	float band = q.y - q.x * 0.18;
	vec3 tint = mix(graphite * 0.74, sky_tint, 0.33 + 0.51 * smoothstep(-0.014, 0.016, band));
	tint *= 1.0 - 0.27 * smoothstep(0.012, 0.075, band);
	float line = abs(q.x + 0.52 * q.y + 0.015);
	tint = mix(tint, sky_tint, 0.26 * (1.0 - smoothstep(0.011, 0.013, line)));
	tint += vec3(0.085) * (1.0 - smoothstep(0.0, 0.001, abs(line - 0.016)));
	tint *= 1.0 - 0.36 * smoothstep(-0.013, -0.005, edge);
	return mix(tint, rim, smoothstep(-0.006, -0.005, edge));
}

vec3 fastener(vec3 base, vec2 q) {
	float dist = length(q);
	if (dist > 0.0055) {
		return base;
	}
	float slot = abs(q.x + 0.53 * q.y);
	vec3 head = mix(seal * 0.34, steel * (0.77 + 69.0 * q.y), smoothstep(0.00035, 0.001, slot));
	return mix(mix(head, seal * 0.32, smoothstep(0.0029, 0.0043, dist)), base, smoothstep(0.0045, 0.0055, dist));
}

vec3 sill_finish(vec3 p, vec3 n, float h) {
	float height = abs(h);
	vec3 paint = mix(seal, graphite, 0.58 + 0.35 * n.y);
	if (height < 0.012) {
		paint = mix(paint * 0.86, steel * 0.92, smoothstep(0.009, 0.012, height));
		vec2 joint = vec2(mod(p.z - 0.026, 0.095) - 0.0475, h);
		return n.x > 0.74 && n.z < 0.42 ? fastener(paint, joint) : paint;
	}
	paint = mix(paint, seal, 0.65 * smoothstep(0.012, 0.016, height));
	paint *= 0.65 + 0.44 * smoothstep(0.001, 0.003, abs(height - 0.021));
	return paint;
}

vec3 inset(vec2 uv, vec2 span) {
	// Мягкая окантовка в углах, простёжка внутри отдельной вставки.
	vec2 d = abs(uv) - span + 0.018;
	float edge = min(max(d.x, d.y), 0.0) + length(max(d, vec2(0.0))) - 0.018;
	vec3 paint = graphite * (0.85 + uv.y);
	if (edge < 0.0) {
		vec2 rib = abs(mod(uv.x + vec2(uv.y, -uv.y), 0.078) - 0.039);
		float groove = min(rib.x, rib.y);
		paint = mix(seal, graphite, 0.44 + 0.21 * smoothstep(0.0, 0.023, groove));
		paint *= 0.57 + 0.43 * smoothstep(0.0, 0.003, groove);
		if (abs(edge + 0.008) < 0.001 && mod(uv.x + uv.y, 0.007) < 0.0044) {
			paint = steel * 0.72;
		}
	}
	paint *= 0.37 + 0.63 * smoothstep(0.0, 0.003, abs(edge));
	return fastener(paint, abs(uv) - span - vec2(0.004));
}
