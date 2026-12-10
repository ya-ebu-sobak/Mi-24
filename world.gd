extends Node3D
# Декорации: небо, солнце, рельеф, вода, дороги, площадка, деревья, здания.
# Только построение сцены, никакой логики; детерминировано по seed,
# чтобы в мультиплеере у всех клиентов мир был одинаковый.

const Terrain = preload("res://terrain.gd")

const ROAD_HALF := 5.0
const DECK_HALF := 6.5

var rng := RandomNumberGenerator.new()
var terrain := Terrain.new()
# AABB построек (центр + половинные размеры) — отдаётся weapons.gd для попаданий
var building_boxes: Array = []

func tcol(h: float) -> Color:
	var c: Color
	if h < Terrain.WATER_LEVEL + 0.3:
		c = Color("61753f").darkened(0.55)   # дно под водой
	elif h < 1.8:
		c = Color("8a7a58")                  # песок у воды
	elif h < 30.0:
		c = Color("61753f")                  # зелень (низины)
	elif h < 150.0:
		c = Color("5f6b3a")                  # кустарник (предгорья)
	elif h < 320.0:
		c = Color("6e6a5e")                  # скалы
	elif h < 500.0:
		c = Color("7b7466")                  # камень
	else:
		c = Color("cfd4d8")                  # снег
	var k := rng.randf_range(0.93, 1.07)
	return Color(c.r * k, c.g * k, c.b * k)

func tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var col := tcol((a.y + b.y + c.y) / 3.0)
	for v in [a, b, c]:
		st.set_color(col)
		st.add_vertex(v)

# Достаточно ли пологое место (чтобы деревья и здания не висели на крутых склонах)
func _flat_spot(x: float, z: float, d := 40.0, maxd := 16.0) -> bool:
	var h0 := Terrain.height(x, z)
	return absf(Terrain.height(x + d, z) - h0) < maxd \
		and absf(Terrain.height(x - d, z) - h0) < maxd \
		and absf(Terrain.height(x, z + d) - h0) < maxd \
		and absf(Terrain.height(x, z - d) - h0) < maxd

func build(world_seed: int) -> void:
	rng.seed = world_seed
	var env := Environment.new()
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.fog_enabled = true
	env.fog_light_color = Color("a9bfcc")
	env.fog_density = 0.00012
	env.fog_sky_affect = 0.25
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	add_child(sun)
	# рельеф
	var n := Terrain.GRID_N
	var size := Terrain.SIZE
	var grid_step := size / n
	var hs := PackedFloat32Array()
	hs.resize((n + 1) * (n + 1))
	for i in n + 1:
		for j in n + 1:
			hs[i * (n + 1) + j] = Terrain.height(-size / 2 + i * grid_step, -size / 2 + j * grid_step)
	# Сетка высот — источник истины для Terrain.surface() (юниты, дороги, мосты)
	Terrain.set_grid(hs)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in n:
		for j in n:
			var x0 := -size / 2 + i * grid_step
			var z0 := -size / 2 + j * grid_step
			var a := Vector3(x0, hs[i * (n + 1) + j], z0)
			var b := Vector3(x0 + grid_step, hs[(i + 1) * (n + 1) + j], z0)
			var c := Vector3(x0, hs[i * (n + 1) + j + 1], z0 + grid_step)
			var d := Vector3(x0 + grid_step, hs[(i + 1) * (n + 1) + j + 1], z0 + grid_step)
			tri(st, a, b, c)
			tri(st, b, d, c)
	st.generate_normals()
	var tm := StandardMaterial3D.new()
	tm.vertex_color_use_as_albedo = true
	tm.roughness = 1.0
	tm.cull_mode = BaseMaterial3D.CULL_DISABLED
	var terr := MeshInstance3D.new()
	terr.mesh = st.commit()
	terr.material_override = tm
	add_child(terr)
	_build_water()
	_build_roads()
	# мосты — физические препятствия: снаряд попадает в настил, а не в воду под ним
	building_boxes.append_array(Terrain.bridge_boxes())
	# площадки: база + авиабазы подскока у фронта (перезарядка и ремонт)
	for pad_xy: Vector2 in [Vector2(Terrain.BASE_X, Terrain.BASE_Z)] + Terrain.AIRBASES:
		var pad := MeshInstance3D.new()
		var pm := CylinderMesh.new()
		pm.top_radius = 14.0
		pm.bottom_radius = 14.0
		pm.height = 0.3
		pad.mesh = pm
		pad.position = Vector3(pad_xy.x, 0.15, pad_xy.y)
		var padm := StandardMaterial3D.new()
		padm.albedo_color = Color("4a4a48")
		pad.material_override = padm
		add_child(pad)
		var ring := MeshInstance3D.new()
		var rm := CylinderMesh.new()
		rm.top_radius = 10.0
		rm.bottom_radius = 10.0
		rm.height = 0.02
		ring.mesh = rm
		ring.position = Vector3(pad_xy.x, 0.32, pad_xy.y)
		var ringm := StandardMaterial3D.new()
		ringm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ringm.albedo_color = Color("c8b24a") if pad_xy != Vector2(Terrain.BASE_X, Terrain.BASE_Z) else Color.WHITE
		ring.material_override = ringm
		add_child(ring)
	# деревья
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 2.2
	cone.height = 9.0
	cone.radial_segments = 5
	cone.rings = 1
	var tmm := MultiMesh.new()
	tmm.transform_format = MultiMesh.TRANSFORM_3D
	tmm.mesh = cone
	tmm.instance_count = 1100
	for i in 1100:
		var p := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(90.0, 4800.0)
		var h := Terrain.height(p.x, p.y)
		while p.length() < 90.0 or h < 1.0 or h > 80.0 or not _flat_spot(p.x, p.y):
			p = Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(90.0, 4800.0)
			h = Terrain.height(p.x, p.y)
		var s := rng.randf_range(0.7, 1.7)
		tmm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3(s, s, s)), Vector3(p.x, h + 4.5 * s, p.y)))
	var tmi := MultiMeshInstance3D.new()
	tmi.multimesh = tmm
	var trm := StandardMaterial3D.new()
	trm.albedo_color = Color("2f4a2a")
	tmi.material_override = trm
	add_child(tmi)
	# здания
	var bmm := MultiMesh.new()
	bmm.transform_format = MultiMesh.TRANSFORM_3D
	bmm.use_colors = true
	bmm.mesh = BoxMesh.new()
	bmm.instance_count = 70
	for i in 70:
		var p := Vector2(rng.randf_range(-3000, 3000), rng.randf_range(-3000, 3000))
		var h := Terrain.height(p.x, p.y)
		while p.length() < 120.0 or h < 1.0 or h > 80.0 or not _flat_spot(p.x, p.y):
			p = Vector2(rng.randf_range(-3000, 3000), rng.randf_range(-3000, 3000))
			h = Terrain.height(p.x, p.y)
		var sc := Vector3(rng.randf_range(8, 26), rng.randf_range(5, 16), rng.randf_range(8, 26))
		var bpos := Vector3(p.x, h + sc.y * 0.5 - 1.0, p.y)
		bmm.set_instance_transform(i, Transform3D(Basis().scaled(sc), bpos))
		bmm.set_instance_color(i, Color.from_hsv(rng.randf_range(0.08, 0.14), 0.12, rng.randf_range(0.5, 0.75)))
		# AABB для попаданий: пуля/ракета бьёт в стену здания, а не в землю под ним
		building_boxes.append([bpos, sc * 0.5])
	var bmi := MultiMeshInstance3D.new()
	bmi.multimesh = bmm
	var bm := StandardMaterial3D.new()
	bm.vertex_color_use_as_albedo = true
	bmi.material_override = bm
	add_child(bmi)

func _build_water() -> void:
	var wm := PlaneMesh.new()
	wm.size = Vector2(Terrain.SIZE * 2.4, Terrain.SIZE * 2.4)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.1, 0.25, 0.35, 0.82)
	mat.roughness = 0.15
	wm.material = mat
	var water := MeshInstance3D.new()
	water.mesh = wm
	water.position = Vector3(0, Terrain.WATER_LEVEL, 0)
	add_child(water)

# Дороги и мосты: единый меш из профилей Terrain.profiles() (шаг 10 м,
# высота = реальный меш + 15 см, мокрые участки — настил моста).
func _build_roads() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var road_col := Color("3d3830")
	var deck_col := Color("55524c")
	var rail_col := Color("7a7264")
	var pier_col := Color("6b675e")
	for prof in Terrain.profiles():
		var pts: PackedVector2Array = prof["pts"]
		var ys: PackedFloat32Array = prof["y"]
		var deck: PackedByteArray = prof["deck"]
		var n := pts.size()
		if n < 2:
			continue
		var nrm := PackedVector2Array()
		nrm.resize(n)
		for i in n:
			var t := (pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)]).normalized()
			nrm[i] = Vector2(-t.y, t.x)   # усреднённая нормаль — стыки без щелей
		for i in n - 1:
			var p0 := pts[i]
			var p1 := pts[i + 1]
			var n0 := nrm[i]
			var n1 := nrm[i + 1]
			if deck[i] == 1 and deck[i + 1] == 1:
				_deck_seg(st, p0, p1, n0, n1, ys[i], ys[i + 1], deck_col, rail_col)
				if i % 5 == 0:
					_pier(st, p0, ys[i], pier_col)
				continue
			var a := _rv(p0 - n0 * ROAD_HALF, ys[i])
			var b := _rv(p0 + n0 * ROAD_HALF, ys[i])
			var c := _rv(p1 + n1 * ROAD_HALF, ys[i + 1])
			var d := _rv(p1 - n1 * ROAD_HALF, ys[i + 1])
			_quad(st, a, b, c, d, road_col)
	st.generate_normals()
	var rm := StandardMaterial3D.new()
	rm.vertex_color_use_as_albedo = true
	rm.cull_mode = BaseMaterial3D.CULL_DISABLED
	rm.roughness = 0.95
	var roads := MeshInstance3D.new()
	roads.mesh = st.commit()
	roads.material_override = rm
	add_child(roads)

# вершина ленты: не ниже реальной поверхности меша (поперечный уклон)
func _rv(p: Vector2, y: float) -> Vector3:
	return Vector3(p.x, maxf(y, Terrain.surface(p.x, p.y) + 0.1), p.y)

func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	for v in [a, b, c, a, c, d]:
		st.set_color(col)
		st.add_vertex(v)

func _deck_seg(st: SurfaceTool, p0: Vector2, p1: Vector2, n0: Vector2, n1: Vector2,
		y0: float, y1: float, col: Color, rail_col: Color) -> void:
	var a := Vector3(p0.x - n0.x * DECK_HALF, y0, p0.y - n0.y * DECK_HALF)
	var b := Vector3(p0.x + n0.x * DECK_HALF, y0, p0.y + n0.y * DECK_HALF)
	var c := Vector3(p1.x + n1.x * DECK_HALF, y1, p1.y + n1.y * DECK_HALF)
	var d := Vector3(p1.x - n1.x * DECK_HALF, y1, p1.y - n1.y * DECK_HALF)
	var dn := Vector3(0, -1.0, 0)
	var up := Vector3(0, 1.0, 0)
	_quad(st, a, b, c, d, col)                                   # проезжая часть
	_quad(st, a + dn, d + dn, c + dn, b + dn, col.darkened(0.3)) # низ
	_quad(st, a, d, d + dn, a + dn, col.darkened(0.15))          # борта
	_quad(st, b, c, c + dn, b + dn, col.darkened(0.15))
	_quad(st, a, d, d + up, a + up, rail_col)                    # перила
	_quad(st, b, c, c + up, b + up, rail_col)

func _pier(st: SurfaceTool, p: Vector2, y_deck: float, col: Color) -> void:
	var bottom := Terrain.surface(p.x, p.y) - 0.5
	var top := y_deck - 1.0
	if top - bottom < 1.0:
		return
	var c := Vector3(p.x, (top + bottom) * 0.5, p.y)
	var h := Vector3(1.4, (top - bottom) * 0.5, 1.4)
	var v := [c + Vector3(-h.x, -h.y, -h.z), c + Vector3(h.x, -h.y, -h.z), c + Vector3(h.x, -h.y, h.z), c + Vector3(-h.x, -h.y, h.z),
		c + Vector3(-h.x, h.y, -h.z), c + Vector3(h.x, h.y, -h.z), c + Vector3(h.x, h.y, h.z), c + Vector3(-h.x, h.y, h.z)]
	_quad(st, v[0], v[1], v[2], v[3], col)
	_quad(st, v[4], v[5], v[6], v[7], col)
	_quad(st, v[0], v[1], v[5], v[4], col)
	_quad(st, v[3], v[2], v[6], v[7], col)
	_quad(st, v[0], v[3], v[7], v[4], col)
	_quad(st, v[1], v[2], v[6], v[5], col)
