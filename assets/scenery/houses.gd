extends RefCounted

# Размер, цвет и положение домов заданы миром. Настраиваем крышу и отделку.
const Terrain = preload("res://terrain.gd")
const ATLAS := "res://assets/scenery/facade.png"
const SHADER := "res://assets/scenery/exterior.gdshader"
const NORMALS := [Vector2.DOWN, Vector2.RIGHT, Vector2.UP, Vector2.LEFT]
const SHADE := [0.0, 0.33, 0.42, 0.17]
const BAYS := 8
const ENTRY := 255

var material := ShaderMaterial.new()
var profile: Image
var _base_colors := PackedColorArray()
var _base_layouts := PackedColorArray()

func _init(count: int) -> void:
	# Четыре строки на дом. В ячейке хранится просвет до земли в восьмых
	# долях метра. Единственная ячейка со значением 255 обозначает вход.
	profile = Image.create_empty(BAYS, count * 4, false, Image.FORMAT_R8)

static func model() -> ArrayMesh:
	# Общая форма для обоих видов кровли. Шейдер опускает карниз, сохраняя
	# высоту конька и исходные габариты. UV ската указывает на его край.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for axis: Vector2 in NORMALS:
		var n := Vector3(axis.x, 0, axis.y)
		var along := Vector3(n.z, 0, -n.x)
		var a := (n - along + Vector3.UP) * 0.5
		var b := (n + along + Vector3.UP) * 0.5
		st.set_normal(n)
		st.set_uv(Vector2.ZERO)
		for p: Vector3 in [a + Vector3.DOWN, a, b, a + Vector3.DOWN, b, b + Vector3.DOWN]:
			st.add_vertex(p)
		st.set_normal(Vector3.UP)
		st.set_uv(axis)
		if n.z != 0.0:
			var u := Vector3(-0.25 * n.z, 0.5, 0)
			var v := Vector3(0.25 * n.z, 0.5, 0)
			for p: Vector3 in [a, u, v, a, v, b]:
				st.add_vertex(p)
		else:
			for p: Vector3 in [a, Vector3(0.25 * n.x, 0.5, 0), b]:
				st.add_vertex(p)
	st.set_normal(Vector3.DOWN)
	st.set_uv(Vector2.ZERO)
	var corner := Vector2(-1, 1)
	for p: Vector2 in [corner, Vector2.ONE, -corner, corner, -corner, -Vector2.ONE]:
		st.add_vertex(Vector3(p.x, -1, p.y) * 0.5)
	st.index()
	return st.commit()

func layout(id: int, center: Vector3, size: Vector3, highest: float) -> Color:
	# Низким домам на пологом склоне даём скатную крышу. На крутом
	# оставляем место под окна даже у самой высокой точки земли.
	var roof := center.y + size.y * 0.5
	var rise := 0.0
	if size.y < 13.6 and id % 5 not in [0, 2]:
		var limit := minf(3.2, minf(size.x, size.z) * 0.215)
		rise = minf(limit, roof - highest - 2.85)
		rise = floorf(rise * 8.0) / 8.0 if rise >= 1.25 else 0.0
	var span := Vector2(size.x, size.z)
	var p := Vector2(center.x, center.z)
	var best := INF
	var entrance := Vector2i.ZERO
	var height := 0.0
	for side in 4:
		var n: Vector2 = NORMALS[side]
		var along := Vector2(n.y, -n.x)
		var width := absf(span.dot(along))
		var count := clampi(floori(width / 3.25 + 0.5), 3, BAYS)
		var mid := p + n * span * 0.5
		for col in count:
			var offset := col + 0.5 - count * 0.5
			var at := mid + along * (width * offset / count)
			var left := Terrain.surface(at.x - along.x, at.y - along.y)
			var right := Terrain.surface(at.x + along.x, at.y + along.y)
			var middle := Terrain.surface(at.x, at.y)
			var top := maxf(middle, maxf(left, right))
			# У самого берега окна считаем от воды, вход оставляем на суше.
			var depth := roof - maxf(top, Terrain.WATER_LEVEL)
			profile.set_pixel(col, id * 4 + side, Color(clampf(roundf((depth - rise) * 8.0), 0, ENTRY - 1) / ENTRY, 0, 0))
			var low := minf(middle, minf(left, right))
			if low < Terrain.WATER_LEVEL:
				continue
			# Предпочитаем пологую площадку ближе к середине длинной
			# освещённой стены. На крутом склоне проверяем запас над дверью.
			var excess := maxf(0.0, top - middle - 0.3)
			var score := absf(offset) * 0.45 + (top - low) * 2.5 + excess * 12.0
			score += maxf(0.0, 3.1 - depth) * 8.0 + absf(depth - size.y + 1.0) * 0.2
			score += SHADE[side] - count * 0.06
			if score < best:
				best = score
				entrance = Vector2i(col, id * 4 + side)
				# При перепаде свыше 30 см уменьшаем зазор под порогом до 4 см.
				height = depth - rise - maxf(0.04, 0.09 - excess)
	# Если всё здание ушло под землю, не рисуем дверь через край крыши.
	if height >= 2.3:
		profile.set_pixelv(entrance, Color.RED)
	height = maxf(2.3, height)
	var floors := maxf(1.0, floorf(height / 3.1 + 0.5))
	return Color(height / floors, floors, id * 4, -rise)

func place(homes: MultiMesh, i: int, center: Vector3, size: Vector3, paint: Color, base: bool, highest: float) -> void:
	var data := layout(i, center, size, highest)
	homes.set_instance_custom_data(i, data)
	if base:
		# Координату по высоте на фундаменте отсчитываем от того же
		# карниза. На склоне порог может быть ниже стыка двух коробок.
		data.a += size.y
		_base_layouts.append(data)
		_base_colors.append(paint)

func coat() -> ShaderMaterial:
	material.shader = load(SHADER)
	material.set_shader_parameter("facade", load(ATLAS))
	material.set_shader_parameter("profile", ImageTexture.create_from_image(profile))
	return material

func prepare_bases(bases: MultiMesh) -> void:
	bases.use_custom_data = true
	bases.use_colors = true
	bases.instance_count = _base_layouts.size()
	for i in bases.instance_count:
		bases.set_instance_custom_data(i, _base_layouts[i])
		bases.set_instance_color(i, _base_colors[i])
