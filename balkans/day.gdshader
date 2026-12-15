shader_type sky;
#include "res://arena/dome.gdshaderinc"

void sky() {
	// Под горизонтом купол продолжается цветом дальнего края сетки.
	COLOR = palette(dome(vec3(EYEDIR.x, max(0.0, EYEDIR.y), EYEDIR.z)));
}
