#include "res://arena/dome.gdshaderinc"

uniform sampler2D elevations : filter_linear_mipmap, repeat_disable;
uniform float extent;

varying vec3 point;
varying vec3 slope;

void vertex() {
	point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	slope = NORMAL;
}

// Центры пикселей совпадают с узлами сетки. В файле сначала меняется Z.
float sample_land(vec2 p, float level) {
	float n = float(textureSize(elevations, 0).x);
	vec2 uv = p.yx / extent * (1.0 - 1.0 / n) + 0.5;
	return textureLod(elevations, uv, level).r;
}

// Высота склона по направлению к солнцу. Соседние участки используют
// одну сетку, поэтому при подгрузке положение теней не меняется.
float shade(vec3 p) {
	float blocked = 0.0;
	float stride = 108.0;
	for (int i = 0; i < 5; i++) {
		vec3 q = p + sunlight * stride;
		float ridge = sample_land(q.xz, float(i) * 0.56);
		blocked = max(blocked, smoothstep(-0.05, 0.175, (ridge - q.y) / stride));
		stride *= 1.92;
	}
	return blocked;
}

vec3 daylight(vec3 color, vec3 eye) {
	return palette(haze(color, eye * 0.61));
}
