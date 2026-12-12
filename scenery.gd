extends RefCounted

# Настройки читаются при построении мира. Ключи запуска не меняют профиль.
const PATH := "user://graphics.cfg"
const OPTIONS := {
	"clouds": ["Облака", "--no-clouds"],
	"water": ["Рябь на воде", "--simple-water"],
	"panel": ["Новая отделка кабины", "--original-panel"],
}

static func saved(cfg: ConfigFile, key: String) -> bool:
	var value = cfg.get_value("scenery", key, true)
	return value if value is bool else true

static func enabled(key: String) -> bool:
	return not OS.get_cmdline_user_args().has(OPTIONS[key][1]) and preference(key)

static func preference(key: String) -> bool:
	var cfg := ConfigFile.new()
	return cfg.load(PATH) != OK or saved(cfg, key)

# Одна сетка для всей рощи. Основание и верхушка совпадают с прежним конусом.
static func conifer(height: float, radius: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bottom := Vector3.DOWN * height * 0.5
	for i in 4:
		var a := bottom + Vector3.RIGHT.rotated(Vector3.UP, i * PI / 2) * 0.22
		var b := bottom + Vector3.RIGHT.rotated(Vector3.UP, (i + 1) * PI / 2) * 0.22
		var rise := Vector3.UP * height * 0.32
		st.set_color(Color("544333"))
		for point in [a, b + rise, b, a, a + rise, b + rise]:
			st.add_vertex(point)
	for layer in 3:
		var tip := bottom + Vector3.UP * height * (0.62 + 0.19 * layer)
		var base := bottom + Vector3.UP * height * (0.18 + 0.21 * layer)
		var reach := radius * (1.0 - 0.21 * layer)
		var rim := PackedVector3Array()
		for i in 8:
			var angle := i * TAU / 8 + layer * 0.47
			var outward := Vector3.RIGHT.rotated(Vector3.UP, angle)
			var length := reach * (1.0 if i % 2 == 0 else 0.69)
			rim.append(base + outward * length + Vector3.UP * (0.38 * (i % 2) + 0.15 * sin(i + layer)))
		for i in 8:
			var a := rim[i]
			var b := rim[(i + 1) % 8]
			st.set_color(Color("294232").lightened(0.035 * layer))
			st.add_vertex(b)
			st.add_vertex(a)
			st.set_color(Color("405b39"))
			st.add_vertex(tip)
	st.generate_normals()
	return st.commit()
