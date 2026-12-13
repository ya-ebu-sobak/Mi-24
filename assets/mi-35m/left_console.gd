extends RefCounted

# Оси правой консоли отражены относительно центра кабины.
# Отсчёт на рисунке слева направо, в локальной системе модели вправо идёт -X.
const ART := "res://assets/mi-35m/left_console.svg"
const ANCHOR := Vector3(0.275, -0.454, 3.794)
const ACROSS := Vector3(0.9345, 0, -0.356)
const DOWN := Vector3(-0.129, -0.932, -0.332)
const SIZE := Vector2(224, 296)
const BORDER := [Vector2(0, 43), Vector2(29, 0), Vector2(189, 0), Vector2(224, 35),
	Vector2(224, 265), Vector2(198, 296), Vector2(24, 296), Vector2(0, 261)]

static func _pos(mm: Vector2) -> Vector3:
	return ANCHOR + (ACROSS * (SIZE.x - mm.x) + DOWN * mm.y) * 0.001

# Задняя кромка уходит в обшивку, внизу у неё меняется уклон.
static func _back(p: Vector3) -> Vector3:
	p.y = minf(p.y, -0.470 + 0.3 * (p.x - 0.320))
	p.z = 4.355 - 0.637 * p.x + 0.659 * p.y - minf(0, p.y + 0.527) * 0.24
	return p

static func _strip(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, tint: Color) -> void:
	st.set_color(tint)
	for point in [a, b, c, a, c, d]:
		st.add_vertex(point)

static func _body(st: SurfaceTool, normal: Vector3) -> void:
	for i in BORDER.size():
		var a: Vector2 = BORDER[i]
		var b: Vector2 = BORDER[(i+1) % BORDER.size()]
		st.set_color(Color.WHITE)
		for mm: Vector2 in [a, b, SIZE * 0.5]:
			st.set_uv(mm / SIZE)
			st.add_vertex(_pos(mm))
		# Белый уголок за пределами контура оставляет цвет граней без изменений.
		st.set_uv(Vector2(4, 4) / SIZE)
		var p := _pos(a)
		var q := _pos(b)
		var r := _pos((a - SIZE * 0.5) * 1.014 + SIZE * 0.5) - normal * 0.0025
		var s := _pos((b - SIZE * 0.5) * 1.014 + SIZE * 0.5) - normal * 0.0025
		_strip(st, p, q, s, r, Color("83969c") if i < 3 else Color("24323b"))
		_strip(st, r, s, _back(s), _back(r), Color("3a5159") if i < 2 else Color("18232a"))

static func _wheel(st: SurfaceTool, center: Vector3, normal: Vector3, angle: float) -> void:
	var tip := center + normal * 0.016
	for i in 24:
		var a := DOWN.rotated(normal, TAU * i / 24) * 0.014
		var b := a.rotated(normal, TAU / 24)
		var bright := (0.93 + 0.48 * a.y / 0.014) * (0.57 if i % 2 else 1.0)
		_strip(st, center+a, center+b, tip+b*0.91, tip+a*0.91, Color("39424b") * bright)
		_strip(st, tip+a*0.91, tip+b*0.91, tip+b*0.82+normal*0.001, tip+a*0.82+normal*0.001,
			Color("677074") * bright)
		st.set_color(Color("40494e"))
		for point in [tip, tip+b*0.82, tip+a*0.82]:
			st.add_vertex(point + normal * 0.001)
	var axis := -DOWN.rotated(normal, angle)
	var u := axis.cross(normal) * 0.0011
	var m := tip + normal * 0.0012 + axis * 0.002
	_strip(st, m-u, m+u, m+u+axis*0.009, m-u+axis*0.009, Color("e7debf"))

static func _rim(st: SurfaceTool, center: Vector3, normal: Vector3, radius: float) -> void:
	var top := center + normal * 0.006
	for i in 48:
		var a := DOWN.rotated(normal, TAU * i / 48) * radius
		var b := a.rotated(normal, TAU / 48)
		var light := a.y / radius
		_strip(st, center+a, center+b, top+b, top+a, Color("151c22"))
		_strip(st, top+a, top+b, top+b*0.92, top+a*0.92, Color("38434c") * (0.86 + 0.53 * light))
		_strip(st, top+a*0.92, top+b*0.92, center+b*0.90, center+a*0.90, Color("1d2224") * (0.9 - 0.65 * light))

static func attach(body: MeshInstance3D, key: Callable) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var normal := ACROSS.cross(DOWN).normalized()
	_body(st, normal)
	_rim(st, _pos(Vector2(65, 57)), normal, 0.041)
	_rim(st, _pos(Vector2(168, 59)), normal, 0.036)
	_wheel(st, _pos(Vector2(135, 139)), normal, -0.63)
	_wheel(st, _pos(Vector2(186, 139)), normal, 0.29)
	for x in [32, 63, 94]:
		for y in [132, 158]:
			key.call(st, _pos(Vector2(x, y)), ACROSS * 0.0085, DOWN * 0.007)
	for x in [149, 187]:
		key.call(st, _pos(Vector2(x, 217)), ACROSS * 0.010, DOWN * 0.010, x == 187, true)
	st.index()
	var material := StandardMaterial3D.new()
	material.albedo_texture = load(ART)
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var piece := MeshInstance3D.new()
	piece.name = "LeftConsole"
	piece.mesh = st.commit()
	piece.material_override = material
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(piece)
