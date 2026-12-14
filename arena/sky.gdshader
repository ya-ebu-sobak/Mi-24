shader_type sky;
#include "res://arena/dome.gdshaderinc"

void sky() {
	COLOR = palette(dome(EYEDIR));
}
