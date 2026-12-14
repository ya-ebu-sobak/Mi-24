shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D paint : filter_linear_mipmap, repeat_disable;
uniform bool tandem;

float value(vec2 coord) {
	return dot(texture(paint, coord).rgb, vec3(0.25, 0.60, 0.15));
}

// На весь круг приходится всего 12–36 текселей. Чётче показываем светлые
// штрихи исходной текстуры, оценивая локальный максимум поперёк мазка.
void fragment() {
	vec3 dye = texture(paint, UV).rgb;
	if (UV2.y > 1.5) {
		vec2 xy = UV2 - vec2(0.0, 4.0);
		vec3 reflected = reflect(-VIEW, NORMAL);
		float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
		float shade = smoothstep(0.83, 1.0, max(abs(xy.x), abs(xy.y)));
		float sky = smoothstep(-0.09, 0.35, reflected.y - 0.21 * xy.y - 0.12 * xy.x);
		dye += vec3(0.28, 0.36, 0.433) * (0.08 + 0.11 * sky + 0.27 * fresnel);
		dye *= 1.0 - 0.48 * shade;
		ROUGHNESS = 0.24;
		SPECULAR = 0.25;
	} else {
		vec2 unit = 1.0 / vec2(textureSize(paint, 0));
		vec2 delta = fwidth(UV) / unit;
		float weight = 1.0 - smoothstep(0.38, 1.0, max(delta.x, delta.y));
		float r = max(length(UV2), 0.0001);
		vec2 axis = (tandem ? vec2(UV2.y, -UV2.x) : UV2) / r;
		vec2 side = vec2(-axis.y, axis.x) * unit;
		vec2 along = axis * unit * 0.84;
		vec3 soft = (texture(paint, UV + side).rgb + texture(paint, UV - side).rgb
				+ texture(paint, UV + along).rgb + texture(paint, UV - along).rgb) * 0.25;
		float luma = dot(dye, vec3(0.25, 0.6, 0.15));
		float peak = value(UV + along) + value(UV - along) + luma * 1.5;
		float left = value(UV - side + along) + value(UV - side - along) + value(UV - side) * 1.5;
		float right = value(UV + side + along) + value(UV + side - along) + value(UV + side) * 1.5;
		float slope = 2.0 * peak - left - right;
		float height = smoothstep(tandem ? 0.045 : 0.20, tandem ? 0.26 : 0.85, slope);
		float x = abs((right - left) * 0.5 / max(slope, 0.02));
		float line = (1.0 - smoothstep(0.072, 0.244, x)) * height * smoothstep(0.54, 0.67, r);
		float rim = smoothstep(0.78, 1.0, r);
		float extra = tandem ? 1.22 : 1.00;
		vec3 ink = max(vec3(0.088, 0.103, 0.115), (dye - 0.14) * extra + 0.12 + (dye - soft) * 0.33);
		ink = mix(ink, vec3(0.85, 0.86, 0.84), line * (tandem ? 0.56 : 0.22));
		// Слабое отражение неба в верхней части стекла.
		float sky = smoothstep(-0.25, 0.89, -UV2.y + VIEW.y * 0.3);
		float gloss = 0.1 + 0.9 * pow(1.0 - max(dot(VIEW, NORMAL), 0.0), 3.0);
		dye = mix(dye, ink, weight) * (1.0 - rim * 0.42);
		dye += vec3(0.26, 0.35, 0.46) * gloss * sky;
		ROUGHNESS = 0.33 + rim * 0.12;
		SPECULAR = 0.20;
	}
	ALBEDO = OUTPUT_IS_SRGB ? dye : pow(dye, vec3(2.2));
}
