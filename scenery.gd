extends RefCounted

# Настройки читаются при построении мира. Ключи запуска не меняют профиль.
const PATH := "user://graphics.cfg"
const OPTIONS := {
	"clouds": ["Облака", "--no-clouds"],
	"ground": ["Детали рельефа", "--simple-ground"],
	"water": ["Рябь на воде", "--simple-water"],
	"smoke": ["Дым и пламя", "--simple-smoke"],
	"panel": ["Новая отделка кабины", "--original-panel"],
}

const DETAIL_KEYS := ["ground", "smoke"]

static func saved(cfg: ConfigFile, key: String) -> bool:
	var choice = cfg.get_value("graphics", "choice", Vector2i(2, 0))
	var low: bool = choice is Vector2i and choice == Vector2i.ZERO
	var fallback := not (key in DETAIL_KEYS and low)
	var value = cfg.get_value("scenery", key, fallback)
	return value if value is bool else fallback

static func enabled(key: String) -> bool:
	return not OS.get_cmdline_user_args().has(OPTIONS[key][1]) and preference(key)

static func preference(key: String) -> bool:
	var cfg := ConfigFile.new()
	return cfg.load(PATH) != OK or saved(cfg, key)

# Одна карта шума на весь мир. Простая раскраска вершин остаётся
# доступна на слабых машинах, в том числе через --simple-ground.
static func land_material() -> Material:
	if not enabled("ground"):
		var plain := StandardMaterial3D.new()
		plain.vertex_color_use_as_albedo = true
		plain.vertex_color_is_srgb = true
		plain.roughness = 1.0
		plain.cull_mode = BaseMaterial3D.CULL_DISABLED
		return plain
	var noise := FastNoiseLite.new()
	noise.seed = 472
	noise.frequency = 0.038
	noise.fractal_octaves = 4
	var grain := NoiseTexture2D.new()
	grain.width = 256
	grain.height = 256
	grain.seamless = true
	grain.generate_mipmaps = true
	grain.noise = noise
	var ground := ShaderMaterial.new()
	ground.shader = load("res://landscape.gdshader")
	ground.set_shader_parameter("grain", grain)
	return ground

# Размер ячейки в метрах совпадает с landscape.gdshader. В xy записан центр,
# в zw — полуразмеры здания или масштаб ели и ноль. Учитываем мягкий край
# во всех соседних ячейках, куда попадает тень.
const CONTACT_SIDE := 240
const CONTACT_CELL := 64.0

static func contact_map(points: PackedVector4Array) -> Image:
	var pixels := PackedVector4Array()
	pixels.resize(CONTACT_SIDE * CONTACT_SIDE)
	var groups := {}
	for point in points:
		var p := Vector2(point.x, point.y)
		var half := Vector2(point.z, point.w) + Vector2(11.0, 19.0)
		if point.w == 0.0:
			half = Vector2(6.5, 10.5) * point.z
		var a := Vector2i(((p - half) / CONTACT_CELL).floor()) + Vector2i.ONE * (CONTACT_SIDE / 2)
		var b := Vector2i(((p + half) / CONTACT_CELL).floor()) + Vector2i.ONE * (CONTACT_SIDE / 2)
		for x in range(maxi(0, a.x), mini(CONTACT_SIDE, b.x + 1)):
			for z in range(maxi(0, a.y), mini(CONTACT_SIDE, b.y + 1)):
				var slot := z * CONTACT_SIDE + x
				if pixels[slot].z == 0.0:
					pixels[slot] = point
				else:
					if not groups.has(slot):
						groups[slot] = [pixels[slot]]
					groups[slot].append(point)
	# Обычно в ячейке один объект или ни одного. Только для групп дописываем
	# список после сетки и храним в ячейке его начало, конец и пометку −1.
	for slot: int in groups:
		var start := pixels.size()
		for point: Vector4 in groups[slot]:
			pixels.append(point)
		pixels[slot] = Vector4(start, pixels.size(), -1.0, 0.0)
	var rows := ceili(pixels.size() / float(CONTACT_SIDE))
	pixels.resize(rows * CONTACT_SIDE)
	return Image.create_from_data(CONTACT_SIDE, rows, false, Image.FORMAT_RGBAF, pixels.to_byte_array())

# Одна сетка для всей рощи. Основание и верхушка совпадают с прежним конусом.
static func conifer(height: float, radius: float) -> ArrayMesh:
	if enabled("ground"):
		return preload("res://assets/scenery/pines.gd").new().build(height, radius)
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
	# Объединяем только вершины с одинаковыми положением, нормалью и цветом.
	st.index()
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	st.set_material(material)
	return st.commit()

# Стандартная развёртка BoxMesh — три грани в ряд, крыша снизу по центру.
# На все здания приходится одна текстура. Цвет штукатурки задаёт MultiMesh.
static func building_atlas() -> Image:
	var img := Image.create_empty(576, 256, false, Image.FORMAT_RGB8)
	img.fill(Color("85837d"))
	for side in 4:
		var x := side % 3 * 192
		var y := side / 3 * 128
		img.fill_rect(Rect2i(x, y, 192, 128), Color("ece9de"))
		img.fill_rect(Rect2i(x, y, 192, 6), Color("73767a"))
		img.fill_rect(Rect2i(x, y+6, 192, 3), Color("acaba2"))
		img.fill_rect(Rect2i(x, y+97, 192, 31), Color("aba9a2"))
		for row in 2:
			for col in 5:
				var a := x + 12 + col * 36
				var b := y + 18 + row * 43
				var door := side == 0 and row == 1 and col == 2
				if side % 2 and col in [1, 3]:
					continue
				img.fill_rect(Rect2i(a-2, b-2, 28, 32), Color("c6c4bc"))
				img.fill_rect(Rect2i(a, b, 24, 66 if door else 26), Color("363f46"))
				var glass := Color("7793a3") if (side + col + row) % 3 else Color("566774")
				img.fill_rect(Rect2i(a+2, b+3, 20, 20), glass)
				img.fill_rect(Rect2i(a+10, b+2, 2, 22), Color("45494b"))
				if not door:
					img.fill_rect(Rect2i(a-2, b+26, 28, 2), Color("faf8ec"))
				else:
					img.fill_rect(Rect2i(a-5, b-5, 34, 5), Color("767876"))
	# Фальцы кровли, парапет и две вентиляционные решётки.
	img.fill_rect(Rect2i(192, 128, 192, 128), Color("b3b4b1"))
	img.fill_rect(Rect2i(195, 131, 186, 122), Color("66686a"))
	img.fill_rect(Rect2i(199, 135, 178, 114), Color("838889"))
	for i in 10:
		img.fill_rect(Rect2i(208 + 18*i, 135, 1, 114), Color("6b7174"))
	for x in [219, 249]:
		img.fill_rect(Rect2i(x+3, 152, 24, 20), Color("535656"))
		img.fill_rect(Rect2i(x, 149, 24, 20), Color("b7bdbd"))
		for i in 5:
			img.fill_rect(Rect2i(x+3, 152 + 3*i, 18, 2), Color("4c5254"))
	img.generate_mipmaps()
	return img
