extends RefCounted

# Отделка готовых мостов. У всех пролётов, стоек и опор одна сетка.
# Ничего не добавляем в поверхность дороги или в список препятствий.
const Terrain = preload("res://terrain.gd")
const RoadMesh = preload("res://road_mesh.gd")
const EDGE := RoadMesh.DECK_HALF
const STEEL := Color("41525a")
const CAP := Color("7a9894")
const PIER := Color("a59b88")
const CONCRETE := Color("827e73")

var _parts: Array[Transform3D] = []
var _colors := PackedColorArray()

func build(grain: Texture2D = null) -> MultiMeshInstance3D:
	_parts.clear()
	_colors.clear()
	for profile in Terrain.profiles():
		var pts: PackedVector2Array = profile.pts
		var deck: PackedByteArray = profile.deck
		var ys: PackedFloat32Array = profile.y
		for i in pts.size() - 1:
			if deck[i] == 0 or deck[i + 1] == 0:
				continue
			var a := Vector3(pts[i].x, ys[i], pts[i].y)
			var b := Vector3(pts[i + 1].x, ys[i + 1], pts[i + 1].y)
			var n0 := _across(pts, i)
			var n1 := _across(pts, i + 1)
			_side(a + n0 * EDGE, b + n1 * EDGE, 1.0)
			_side(a - n0 * EDGE, b - n1 * EDGE, -1.0)
			# Опоры расставлены в тех же точках, что и в RoadMesh.generate.
			if i % 5 == 0:
				_pier(a, n0)
	var paint := ShaderMaterial.new()
	paint.shader = preload("res://assets/scenery/bridges.gdshader")
	paint.set_shader_parameter("grain", grain)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = BoxMesh.new()
	batch.instance_count = _parts.size()
	for i in _parts.size():
		batch.set_instance_transform(i, _parts[i])
		batch.set_instance_color(i, _colors[i])
	var detail := MultiMeshInstance3D.new()
	detail.name = "Bridges"
	detail.multimesh = batch
	detail.material_override = paint
	detail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return detail

# Те же усреднённые касательные, что у настила.
func _across(pts: PackedVector2Array, i: int) -> Vector3:
	var t := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(0, i - 1)]).normalized()
	return Vector3(t.y, 0, -t.x)

func _bar(pos: Vector3, frame: Basis, width: float, height: float, depth: float, color: Color) -> void:
	var axes := Basis(frame.x * width, frame.y * height, frame.z * depth)
	_parts.append(Transform3D(axes, pos))
	_colors.append(color)

func _side(a: Vector3, b: Vector3, sign_side: float) -> void:
	var length := Vector2(b.x - a.x, b.z - a.z).length()
	if length < 0.001:
		return
	var along := (b - a) / length
	var frame := Basis(Vector3(along.z, 0, -along.x), Vector3.UP, along)
	var inside := -frame.x * sign_side
	var mid := (a + b) * 0.5
	# Поручень, стойки, катафот с внутренней стороны парапета.
	_bar(mid + inside * 0.145 + Vector3.UP * 0.89, frame, 0.24, 0.123, length, STEEL)
	_bar(mid + inside * 0.151 + Vector3.UP * 0.969, frame, 0.268, 0.044, length, CAP)
	_bar(mid + inside * 0.162 + Vector3.UP * 0.091, frame, 0.272, 0.18, length, CONCRETE)
	for t in [0.25, 0.75]:
		var post := a.lerp(b, t)
		_bar(post + inside * 0.174 + Vector3.UP * 0.49, frame, 0.302, 0.88, 0.22, STEEL)
		_bar(post + inside * 0.341 + Vector3.UP * 0.69, frame, 0.04, 0.19, 0.11, Color("e6a339"))
	# Продольные балки под плитой, нижняя полка светлее стенки.
	_bar(mid + inside * 1.07 - Vector3.UP * 1.22, frame, 0.27, 0.51, length, STEEL)
	_bar(mid + inside * 1.07 - Vector3.UP * 1.48, frame, 0.68, 0.15, length, CAP)

func _pier(top: Vector3, across: Vector3) -> void:
	var bottom := Terrain.surface(top.x, top.z) - 0.5
	var clear := top.y - 1.0 - maxf(bottom, Terrain.WATER_LEVEL)
	if clear < 1.0:
		return
	var frame := Basis(across, Vector3.UP, across.cross(Vector3.UP))
	_bar(top - Vector3.UP * 1.82, frame, 11.83, 0.56, 3.45, PIER)
	_bar(top - Vector3.UP * 1.98, frame, 11.97, 0.19, 3.57, CONCRETE)
	if clear > 2.5:
		for side in [-1.0, 1.0]:
			var axis := frame.rotated(frame.z, side * 0.32)
			_bar(top + across * (side * 2.47) - Vector3.UP * 2.29, axis, 3.63, 0.67, 2.58, CONCRETE)
	# У уреза воды бетон темнее. На берегу цоколь не нужен.
	if bottom < Terrain.WATER_LEVEL and clear > 2.6:
		var foot := Vector3(top.x, Terrain.WATER_LEVEL, top.z)
		_bar(foot, Basis.IDENTITY, 4.15, 0.93, 4.15, Color("536467"))
		_bar(foot + Vector3.UP * 0.55, Basis.IDENTITY, 3.96, 0.19, 3.96, PIER)
