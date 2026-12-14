extends RefCounted

# Две плоскости повторяют левый скос над и под линией перегиба.
const ART := "res://assets/mi-35m/left_console.svg"
const ANCHOR := Vector3(0.299, -0.477, 3.801)
const ACROSS := Vector3(0.8613, 0, -0.5082)
const DOWN := Vector3(-0.1722, -0.9409, -0.2918)
const ATLAS := Vector2(224, 504)
const LOWER := Vector2(0, 208)
const BLANK := (LOWER + Vector2(4, 4)) / ATLAS
const CAP := [Vector2(0, 0), Vector2(44, 0), Vector2(184, 198), Vector2(0, 198)]
const SIZE := Vector2(224, 296)
const BORDER := [Vector2(0, 43), Vector2(29, 0), Vector2(189, 0), Vector2(224, 35),
	Vector2(224, 265), Vector2(198, 296), Vector2(24, 296), Vector2(0, 261)]

static func _pos(mm: Vector2) -> Vector3:
	return ANCHOR + (ACROSS * (SIZE.x - mm.x) + DOWN * mm.y) * 0.001

static func _strip(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, tint: Color) -> void:
	st.set_color(tint)
	for point in [a, b, c, a, c, d]:
		st.add_vertex(point)

# Верхняя секция идёт вдоль шва центрального щитка. Ниже линии
# перегиба основания обеих частей лежат на одной плоскости.
static func _support(mm: Vector2) -> Vector3:
	var x := 0.487 - mm.x * 0.001
	var y := -0.279 - mm.y * 0.001
	return Vector3(x, y, 4.187 - 0.59 * x + 0.419 * y + 0.31 * maxf(0.0, y + 0.477))

static func _cover(st: SurfaceTool) -> void:
	st.set_color(Color.WHITE)
	for i in [0, 1, 2, 0, 2, 3]:
		var mm: Vector2 = CAP[i]
		st.set_uv((mm + Vector2(4, 4)) / ATLAS)
		st.add_vertex(_support(mm))
	st.set_uv(BLANK)
	var back := Vector3.BACK * 0.045
	var lip := Vector3.BACK * 0.003
	var seal := Vector3.BACK * 0.009
	for i in [3, 0, 1]:
		var p := _support(CAP[i])
		var q := _support(CAP[(i + 1) % CAP.size()])
		# Узкая кромка, уплотнитель и стенка в тени под стыком.
		_strip(st, p, q, q + lip, p + lip, Color("46555b"))
		_strip(st, p + lip, q + lip, q + seal, p + seal, Color("111720"))
		_strip(st, p + seal, q + seal, q + back, p + back, Color("25343e"))
	var a := _support(CAP[3])
	var b := _support(CAP[2])
	var c := _support(Vector2(228, 596))
	var d := _support(Vector2(0, 596))
	var e := b.lerp(c, 0.72)
	var f := a.lerp(d, 0.72)
	_strip(st, a, b, e, f, Color("273742"))
	_strip(st, b, c, c + Vector3.BACK * 0.025, b + back, Color("25343e"))
	# Полоса под приборным блоком занимает свободный угол того же атласа.
	st.set_color(Color.WHITE)
	var points := [f, e, c, d]
	var uv := [Vector2(108, 6), Vector2(218, 6), Vector2(218, 60), Vector2(108, 60)]
	for i in [0, 1, 2, 0, 2, 3]:
		st.set_uv(uv[i] / ATLAS)
		st.add_vertex(points[i])
	st.set_uv(BLANK)
	# Отогнутые жалюзи выступают над затемнёнными прорезями.
	for i in 10:
		var left := _support(Vector2(22, 45 + i * 8))
		var right := _support(Vector2(46 + 5.3 * i, 45 + i * 8))
		var blade := Vector3(0, -0.002, -0.004)
		var edge := blade + Vector3.DOWN * 0.001
		_strip(st, left, right, right + blade, left + blade, Color("3e494e"))
		_strip(st, left + blade, right + blade, right + edge, left + edge, Color("1b232a"))

static func _body(st: SurfaceTool, normal: Vector3) -> void:
	for i in BORDER.size():
		var a: Vector2 = BORDER[i]
		var b: Vector2 = BORDER[(i+1) % BORDER.size()]
		st.set_color(Color.WHITE)
		for mm: Vector2 in [a, b, SIZE * 0.5]:
			st.set_uv((mm + LOWER) / ATLAS)
			st.add_vertex(_pos(mm))
		# Белый уголок за пределами контура оставляет цвет граней без изменений.
		st.set_uv(BLANK)
		var p := _pos(a)
		var q := _pos(b)
		var r := _pos((a - SIZE * 0.5) * 1.014 + SIZE * 0.5) - normal * 0.0025
		var s := _pos((b - SIZE * 0.5) * 1.014 + SIZE * 0.5) - normal * 0.0025
		_strip(st, p, q, s, r, Color("627780") if i < 3 else Color("24323b"))
		_strip(st, r, s, s - normal * 0.011, r - normal * 0.011, Color("283c44") if i < 2 else Color("10191f"))

static func _wheel(st: SurfaceTool, center: Vector3, normal: Vector3, angle: float) -> void:
	var tip := center + normal * 0.016
	for i in 24:
		var a := DOWN.rotated(normal, TAU * i / 24) * 0.014
		var b := a.rotated(normal, TAU / 24)
		var bright := (0.84 + 0.44 * a.y / 0.014) * (0.44 if i % 2 else 1.0)
		_strip(st, center+a, center+b, tip+b*0.91, tip+a*0.91, Color("39424b") * bright)
		_strip(st, tip+a*0.91, tip+b*0.91, tip+b*0.82+normal*0.001, tip+a*0.82+normal*0.001,
			Color("677074") * bright)
		st.set_color(Color("343d45"))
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
		_strip(st, top+a, top+b, top+b*0.92, top+a*0.92, Color("394447") * (0.79 + 0.52 * light))
		_strip(st, top+a*0.92, top+b*0.92, center+b*0.90, center+a*0.90, Color("1d2224") * (0.9 - 0.65 * light))

static func attach(body: MeshInstance3D, key: Callable) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var normal := ACROSS.cross(DOWN).normalized()
	_cover(st)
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
