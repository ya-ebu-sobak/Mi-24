uniform bool ripples = true;

// Волнение привязано к координатам берега. Бирюзовая полоса — условное
// мелководье по плавному краю сетки высот, а не карта морских глубин.
vec3 water(vec2 p, float h, vec3 ray, float dist, float t) {
	if (!ripples) {
		t = 0.0;
	}
	vec2 wind = ATLAS_TURN * p;
	vec4 swell = smooth_grain(wind / 847.0 + t * 0.004);
	vec4 chop = noise4(wind * vec2(0.027, 0.088) + vec2(-0.096, 0.32) * t);
	vec2 waves = (swell.rg - 0.5) * 0.035 + (chop.rg - 0.5) * 0.139;
	float foam = 0.0;
	if (!ripples) {
		waves = vec2(0.0);
	} else if (!simple) {
		vec4 crests = noise4(wind * vec2(0.117, 0.44) - vec2(0.14, 0.53) * t);
		vec4 fine = noise4(ATLAS_TURN * p / 1.58 + vec2(0.089, -0.87) * t);
		float strength = 1.0 - smoothstep(3600.0, 9150.0, dist);
		waves += ((crests.rg - 0.5) * 0.215 + (fine.rg - 0.5) * 0.17) * strength;
		foam = smoothstep(0.687, 0.840, 0.51 * crests.b + 0.34 * chop.a + 0.15 * swell.a);
		foam *= strength * (0.51 + fine.a);
	}
	float shelf = 1.0 - smoothstep(0.0, 6.97, -h);
	vec3 sea = mix(vec3(0.012, 0.219, 0.352), vec3(0.029, 0.396, 0.493), swell.b);
	sea = mix(sea, vec3(0.273, 0.751, 0.687), shelf * (0.664 + 0.27 * swell.r));
	vec3 normal = normalize(vec3(waves.x, 1.0, waves.y));
	vec3 reflected = reflect(ray, normal);
	float fresnel = pow(1.0 - clamp(dot(normal, -ray), 0.0, 1.0), 3.6);
	sea = mix(sea, dome(reflected), 0.057 + 0.54 * fresnel);
	float sun = clamp(dot(sunlight, reflected), 0.0, 1.0);
	vec3 sparkle = vec3(1.0, 0.747, 0.396) * (0.19 * pow(sun, 49.0) + 1.22 * pow(sun, 547.0));
	float wash = smoothstep(-1.28, 0.34, h + (chop.b - 0.5) * 0.82);
	return mix(sea + sparkle, vec3(0.954, 0.992, 0.877), 0.69 * max(wash, foam));
}
