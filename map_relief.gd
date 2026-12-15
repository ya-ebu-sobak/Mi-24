extends ColorRect

# Общая подложка карт. Все окна читают одну сетку рельефа.
# Когда удалён последний узел карты, текстура освобождается.
enum Style { ROAD, PREVIEW, REGION, FLIGHT }
const Terrain = preload("res://terrain.gd")
const WIDTH := Terrain.GRID_N + 1
static var _shared_heights: WeakRef
var _sheet := TextureRect.new()
var _paint := ShaderMaterial.new()
var _frame := Rect2()
var _scale := 0.0
var _style: Style
var roads: ArrayMesh

func _init(style: Style) -> void:
	_style = style
	color = Color.TRANSPARENT
	show_behind_parent = true
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_sheet.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_sheet.texture_filter = TEXTURE_FILTER_LINEAR
	_sheet.texture_repeat = TEXTURE_REPEAT_DISABLED
	# На карте M ось Z идёт вниз, в планировании и поездке — вверх.
	_sheet.flip_v = style == Style.FLIGHT
	_sheet.material = _paint
	_sheet.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_sheet)

func _load_grid() -> void:
	var heights: ImageTexture = _shared_heights.get_ref() if _shared_heights else null
	if not heights:
		var data := Terrain._hgrid.to_byte_array()
		heights = ImageTexture.create_from_image(Image.create_from_data(WIDTH, WIDTH, false, Image.FORMAT_RF, data))
		_shared_heights = weakref(heights)
	_paint.shader = preload("res://map_relief.gdshader")
	_paint.set_shader_parameter("level", Terrain.WATER_LEVEL)
	_paint.set_shader_parameter("preview", _style == Style.PREVIEW)
	_paint.set_shader_parameter("overview", _style == Style.REGION)
	_sheet.texture = heights

func project(frame: Rect2, pixels_per_m: float) -> bool:
	if pixels_per_m <= 0.0 or Terrain._hgrid.size() != WIDTH * WIDTH:
		return false
	if not _sheet.texture:
		_load_grid()
	if _frame == frame and pixels_per_m == _scale:
		return true
	_frame = frame
	_scale = pixels_per_m
	_sheet.position = frame.position
	_sheet.size = frame.size
	_paint.set_shader_parameter("extent", frame.size / (pixels_per_m * Terrain.SIZE))
	if _style == Style.REGION:
		roads = _roads(Transform2D(Vector2(_scale, 0), Vector2(0, -_scale), frame.get_center()))
	return true

# Все дороги карты рисуем за один проход. У каждой линии середина
# плотная, а края плавно сходят на нет. Размеры заданы в пикселях.
static func _roads(to_map: Transform2D) -> ArrayMesh:
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	const OCHRE := Color("efd6a36b")
	const EDGE := Color("efd6a300")
	var strip := PackedColorArray([EDGE, OCHRE, OCHRE, EDGE])
	for road: PackedVector2Array in Terrain.roads():
		var row := to_map * road
		for i in row.size():
			var a := row[maxi(i - 1, 0)]
			var b := row[mini(i + 1, row.size() - 1)]
			var side := a.direction_to(b).orthogonal()
			var first := points.size()
			for offset: float in [-1.16, -0.23, 0.23, 1.16]:
				points.append(row[i] + side * offset)
			colors.append_array(strip)
			if i > 0:
				for j in range(first, first + 3):
					indices.append_array(PackedInt32Array([j - 4, j, j + 1, j - 4, j + 1, j - 3]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
