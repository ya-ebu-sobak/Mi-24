extends RefCounted

# Все грани квартала собираются в одну сетку. UV — в метрах, UV2
# хранит вид отделки и длину стены для целого числа окон.
enum { PLAIN, ROAD, WALL, ROOF, PAINT, LEAVES, PAVING }
var _points := PackedVector3Array()
var _normals := PackedVector3Array()
var _surface := PackedColorArray()
var _uv := PackedVector2Array()
var _style := PackedVector2Array()
var _indices := PackedInt32Array()

func face(a: Vector3, b: Vector3, c: Vector3, d: Vector3, tint: Color, kind := PLAIN, offset := 0.0) -> void:
	var n := (b - a).cross(c - a).normalized()
	var w := a.distance_to(d)
	var h := a.distance_to(b)
	var start := _points.size()
	var triangle := c == d
	_points.append(a)
	_points.append(b)
	_points.append(c)
	if not triangle:
		_points.append(d)
	_uv.append(Vector2(0, offset))
	_uv.append(Vector2(0, h + offset))
	_uv.append(Vector2(w, h + offset))
	if not triangle:
		_uv.append(Vector2(w, offset))
	for i in (3 if triangle else 4):
		_normals.append(n)
		_style.append(Vector2(kind, w))
		_surface.append(tint)
	_indices.append(start)
	_indices.append(start + 1)
	_indices.append(start + 2)
	if not triangle:
		_indices.append(start)
		_indices.append(start + 2)
		_indices.append(start + 3)

# Начало системы координат по центру основания.
func block(pose: Transform3D, size: Vector3, color: Color, kind := PLAIN) -> void:
	var x := pose.basis.x * size.x
	var y := pose.basis.y * size.y
	var z := pose.basis.z * size.z
	var o := pose.origin - (x + z) * 0.5
	face(o, o + y, o + y + x, o + x, color, kind)
	face(o + x, o + x + y, o + x + y + z, o + x + z, color, kind)
	face(o + x + z, o + x + y + z, o + z + y, o + z, color, kind)
	face(o + z, o + z + y, o + y, o, color, kind)
	face(o + y, o + y + z, o + y + z + x, o + y + x, color, PLAIN if kind == WALL else kind)

func ground(pose: Transform3D, width: float, depth: float, color: Color, kind := PAVING) -> void:
	var x := pose.basis.x * width
	var z := pose.basis.z * depth
	var o := pose.origin - (x + z) * 0.5
	face(o, o + z, o + x + z, o + x, color, kind)

func cottage(pose: Transform3D, size: Vector3, wall: Color, roof: Color, simple: bool) -> void:
	block(pose, size, wall, WALL)
	var beam := pose.translated_local(Vector3.UP * size.y)
	block(beam, Vector3(size.x + 0.9, 0.35, size.z + 1.1), Color("533831"))
	var center := beam.origin + Vector3.UP * 0.33
	var x := beam.basis.x * (size.x + 0.9) * 0.5
	var z := beam.basis.z * (size.z + 1.1) * 0.5
	var rise := Vector3.UP * size.z * 0.31
	face(center - x - z, center - x + rise, center + x + rise, center + x - z, roof, ROOF)
	face(center + x + z, center + x + rise, center - x + rise, center - x + z, roof, ROOF)
	for side in [-1.0, 1.0]:
		var end: Vector3 = center + side * x
		face(end + z * side, end - z * side, end + rise, end + rise, wall.darkened(0.23))
	if not simple:
		var chimney := beam.translated_local(Vector3(-size.x * 0.28, 0, -size.z * 0.16))
		block(chimney, Vector3(1.0, rise.y + 0.55, 0.93), Color("ab8062"))
		block(chimney.translated(Vector3.UP * (rise.y + 0.55)), Vector3(1.2, 0.36, 1.15), Color("583d34"))

func tree(p: Vector3, radius: float, height: float, color: Color, simple: bool) -> void:
	var crown := p + Vector3.UP * height * 0.4
	var top := p + Vector3.UP * height
	var bottom := p
	var count := 4 if simple else 6
	var a := crown + Vector3.RIGHT * radius
	for i in count:
		var angle := TAU * (i + 1) / count
		var b := crown + Vector3(cos(angle), 0, sin(angle)) * radius
		face(a, top, b, b, color, LEAVES)
		face(b, bottom, a, a, color.darkened(0.35), LEAVES)
		a = b

func mesh() -> ArrayMesh:
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = _points
	data[Mesh.ARRAY_NORMAL] = _normals
	data[Mesh.ARRAY_TEX_UV] = _uv
	data[Mesh.ARRAY_TEX_UV2] = _style
	data[Mesh.ARRAY_COLOR] = _surface
	data[Mesh.ARRAY_INDEX] = _indices
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	return result
