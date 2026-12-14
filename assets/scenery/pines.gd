extends RefCounted

# У всех деревьев общая сетка. Ярусы видны сверху, изогнутые боковые
# ветви заполняют промежутки, если смотреть вдоль земли.
var positions := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var coords := PackedVector2Array()
var indices := PackedInt32Array()

func _vertex(point: Vector3, normal: Vector3, uv: Vector2, color: Color) -> void:
	positions.append(point)
	normals.append(normal.normalized())
	coords.append(uv)
	colors.append(color)

func _bark(bottom: Vector3, height: float) -> void:
	# Нулевая альфа цвета помечает кору. Шейдер изменяет ширину только у хвои.
	for i in 4:
		var n := Vector3.RIGHT.rotated(Vector3.UP, i * TAU / 4.0)
		var u := 0.008 + 0.048 * (i % 2)
		var top := bottom + n * 0.10 + Vector3.UP * height * 0.32
		_vertex(bottom + n * 0.2, n, Vector2(u, 0.17), Color(0.96, 0.92, 0.90, 0.0))
		_vertex(top, n, Vector2(u, 0.02), Color(0.53, 0.52, 0.47, 0.0))
		var a := i * 2
		var b := (a + 2) % 8
		indices.append_array(PackedInt32Array([a, b + 1, b, a, a + 1, b + 1]))

func _side(bottom: Vector3, height: float, radius: float, side: int, tip: int) -> void:
	var a := positions.size()
	var axis := Vector3.RIGHT.rotated(Vector3.UP, side * TAU / 3.0)
	var across := axis.cross(Vector3.UP)
	var u := coords[tip].x
	for sign_x: int in [-1, 1]:
		var n := axis * sign_x
		var p := (n * 0.93 + across * 0.31) * radius
		var low := bottom + Vector3.UP * height * (0.124 + 0.013 * side)
		var shoulder := bottom + Vector3.UP * height * (0.49 + 0.035 * sign_x)
		var lower_uv := Vector2(u + sign_x * 0.123, 0.955)
		_vertex(low + p, n + Vector3.UP * 0.6 + across * 0.25, lower_uv, Color(0.74, 0.79, 0.81))
		var middle := shoulder + (n * 0.719 + across * 0.10) * radius
		var upper_uv := Vector2(u + sign_x * 0.084, 0.51)
		_vertex(middle, n + Vector3.UP * 0.81 + across * 0.16, upper_uv, Color(0.96, 0.98, 1.0))
	indices.append_array(PackedInt32Array([a, a + 1, a + 3, a, a + 3, a + 2, a + 1, tip, a + 3]))

func _layer(bottom: Vector3, height: float, radius: float, layer: int) -> void:
	var count := 5
	var start := positions.size()
	var center := Vector2(0.25, 0.5)
	var tip := bottom + Vector3.UP * height * (0.331 + 0.208 * layer)
	_vertex(tip, Vector3.UP, center, Color(0.73, 0.74, 0.85))
	for j in count:
		var angle := TAU * j / count + 0.82 * layer
		var n := Vector3.RIGHT.rotated(Vector3.UP, angle)
		var y := height * (0.268 + 0.226 * layer + 0.063 * sin(j * 1.7 + layer * 1.9))
		var point := bottom + Vector3.UP * y + n * radius * (0.94 - layer * 0.206)
		var uv := center + Vector2.from_angle(angle + layer * 1.16) * Vector2(0.249, 0.498)
		_vertex(point, n + Vector3.UP * 0.71, uv, Color(0.98, 0.97, 0.96))
		indices.append_array(PackedInt32Array([start, start + 1 + (j + 1) % count, start + 1 + j]))

func build(height: float, radius: float) -> ArrayMesh:
	var bottom := Vector3.DOWN * height * 0.5
	_bark(bottom, height)
	# Три боковых силуэта делят две вершины на макушке.
	var tip := positions.size()
	_vertex(bottom + Vector3.UP * height, Vector3.UP, Vector2(0.625, 0), Color.WHITE)
	_vertex(bottom + Vector3.UP * height * 0.964, Vector3.UP, Vector2(0.875, 0), Color.WHITE)
	for side in 3:
		_side(bottom, height, radius, side, tip + side % 2)
	for layer in 3:
		_layer(bottom, height, radius, layer)
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = positions
	data[Mesh.ARRAY_NORMAL] = normals
	data[Mesh.ARRAY_TEX_UV] = coords
	data[Mesh.ARRAY_COLOR] = colors
	data[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	var material := ShaderMaterial.new()
	material.shader = load("res://assets/scenery/needle.gdshader")
	material.set_shader_parameter("needles", load("res://assets/scenery/needle.png"))
	mesh.surface_set_material(0, material)
	return mesh
