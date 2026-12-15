shader_type spatial;

// Сборные панели цоколя. На крутом берегу нижние этажи видны целиком.
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
varying vec2 wall;
varying flat float height;

void vertex() {
	vec3 extent = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	height = extent.y;
	wall = vec2(dot(VERTEX.xz * extent.xz, vec2(NORMAL.z, -NORMAL.x)), (0.5 - VERTEX.y) * height);
}

float strip(float d, float edge, float pixel) {
	return clamp((edge - abs(d)) / pixel + 0.5, 0.0, min(1.0, 2.0 * edge / pixel));
}

void fragment() {
	vec2 p = wall;
	vec2 px = max(fwidth(p), vec2(0.002));
	vec2 joint = abs(fract(p / vec2(3.2, 3.8) + 0.5) - 0.5) * vec2(3.2, 3.8);
	vec2 noise = texture(grain, p * vec2(0.042, 0.007)).rg - 0.5;
	float speckle = texture(grain, p * 0.36).b - 0.5;
	float seam = max(strip(joint.x, 0.025, px.x), strip(joint.y, 0.036, px.y));
	float cornice = strip(joint.y - 0.19, 0.085, px.y);
	float pillar = strip(joint.x, 0.29, px.x);
	vec3 tint = vec3(0.483, 0.481, 0.443) + 0.101 * speckle + 0.09 * noise.x + 0.135 * noise.y;
	tint *= 0.84 + 0.16 * pillar + 0.1 * cornice - 0.41 * seam;
	if (height > 3.7) {
		float vent = strip(joint.x - 1.6, 1.02, px.x) * strip(mod(p.y, 3.8) - 1.26, 0.46, px.y);
		float slat = strip(mod(p.y + 0.02, 0.14) - 0.07, 0.028, px.y);
		tint = mix(tint, vec3(0.111, 0.155, 0.168) + 0.105 * slat, vent);
	}
	tint *= 0.67 + 0.33 * smoothstep(0.0, 0.48, p.y);
	ALBEDO = OUTPUT_IS_SRGB ? tint : tint * tint;
	ROUGHNESS = 0.89;
}
