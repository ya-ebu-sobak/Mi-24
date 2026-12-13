// Волнение привязано к координатам берега. Бирюзовая полоса — условное
// мелководье по плавному краю сетки высот, а не карта морских глубин.
vec3 water(vec2 p, float h, vec3 ray, float dist, float t) {
	vec2 wind = TURN * p;
	vec4 swell = soft_noise(wind / 847.0 + t * 0.004);
	vec4 chop = noise4(wind * vec2(0.027, 0.088) + vec2(-0.096, 0.32) * t);
	vec2 waves = (swell.rg - 0.5) * 0.025 + (chop.rg - 0.5) * 0.165;
	float foam = 0.0;
	if (!simple) {
		vec4 crests = noise4(wind * vec2(0.117, 0.44) - vec2(0.14, 0.53) * t);
		vec4 ripples = noise4(TURN * p / 1.58 + vec2(0.089, -0.87) * t);
		float strength = 1.0 - smoothstep(3600.0, 9150.0, dist);
		waves += ((crests.rg - 0.5) * 0.215 + (ripples.rg - 0.5) * 0.17) * strength;
		foam = smoothstep(0.687, 0.840, 0.51 * crests.b + 0.34 * chop.a + 0.15 * swell.a);
		foam *= strength * (0.51 + ripples.a);
	}
	float shelf = 1.0 - smoothstep(0.0, 6.97, -h);
	vec3 sea = mix(vec3(0.024, 0.195, 0.305), vec3(0.033, 0.349, 0.438), swell.b);
	sea = mix(sea, vec3(0.097, 0.517, 0.553), shelf * (0.56 + 0.37 * swell.r));
	vec3 normal = normalize(vec3(waves.x, 1.0, waves.y));
	vec3 reflected = reflect(ray, normal);
	float fresnel = pow(1.0 - clamp(dot(normal, -ray), 0.0, 1.0), 3.6);
	sea = mix(sea, air(reflected), 0.016 + 0.56 * fresnel);
	float sun = clamp(dot(SUN, reflected), 0.0, 1.0);
	vec3 sparkle = vec3(1.0, 0.811, 0.573) * (0.16 * pow(sun, 64.0) + 1.75 * pow(sun, 485.0));
	float wash = smoothstep(-1.28, 0.34, h + (chop.b - 0.5) * 0.82);
	return mix(sea + sparkle, vec3(0.92, 0.965, 0.922), 0.62 * max(wash, foam));
}
