extends Node3D
# Декорации: небо, солнце, рельеф, вода, дороги, площадка, деревья, здания.
# Только построение сцены, никакой логики; детерминировано по seed,
# чтобы в мультиплеере у всех клиентов мир был одинаковый.

const Terrain = preload("res://terrain.gd")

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
	elif h > 120.0:
		c = Color("cfd4d8")                  # снег
	elif h > 40.0:
		c = Color("6e6a5e")                  # скалы
	else:
		c = Color("61753f")
	var k := rng.randf_range(0.93, 1.07)
	return Color(c.r * k, c.g * k, c.b * k)

func tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var col := tcol((a.y + b.y + c.y) / 3.0)
	for v in [a, b, c]:
		st.set_color(col)
		st.add_vertex(v)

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
	env.fog_density = 0.00016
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
	_build_bridges()
	# площадка
	var pad := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 14.0
	pm.bottom_radius = 14.0
	pm.height = 0.3
	pad.mesh = pm
	pad.position = Vector3(Terrain.BASE_X, 0.15, Terrain.BASE_Z)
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
	ring.position = Vector3(Terrain.BASE_X, 0.32, Terrain.BASE_Z)
	var ringm := StandardMaterial3D.new()
	ringm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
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
		while p.length() < 90.0 or h < 1.0 or h > 80.0:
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
		while p.length() < 120.0 or h < 1.0:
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

# Ленты дорог по полилиниям terrain: шаг ~40 м, ширина ±5 м, чуть над рельефом
func _build_roads() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var col := Color("3d3830")
	for pts in terrain.roads():
		for i in pts.size() - 1:
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var seg: float = a.distance_to(b)
			var steps := maxi(1, int(ceil(seg / 40.0)))
			for k in steps:
				var t0 := float(k) / steps
				var t1 := float(k + 1) / steps
				var p0 := a.lerp(b, t0)
				var p1 := a.lerp(b, t1)
				var nv := (b - a).normalized()
				var perp := Vector2(-nv.y, nv.x) * 5.0
				var q0 := Vector3(p0.x - perp.x, _road_y(p0.x, p0.y), p0.y - perp.y)
				var q1 := Vector3(p0.x + perp.x, _road_y(p0.x, p0.y), p0.y + perp.y)
				var q2 := Vector3(p1.x - perp.x, _road_y(p1.x, p1.y), p1.y - perp.y)
				var q3 := Vector3(p1.x + perp.x, _road_y(p1.x, p1.y), p1.y + perp.y)
				for v in [q0, q1, q2, q1, q3, q2]:
					st.set_color(col)
					st.add_vertex(v)
	var rm := StandardMaterial3D.new()
	rm.vertex_color_use_as_albedo = true
	rm.cull_mode = BaseMaterial3D.CULL_DISABLED
	var roads := MeshInstance3D.new()
	roads.mesh = st.commit()
	roads.material_override = rm
	add_child(roads)

# Высота полотна дороги в точке: настил моста в коридоре переправы, иначе земля + 12 см
func _road_y(x: float, z: float) -> float:
	var by := Terrain.bridge_y(x, z)
	if by > -1.0e8:
		return by
	return Terrain.surface(x, z) + 0.12

# Мосты: настил (BoxMesh) и перила над каждым пролётом из terrain.bridges()
func _build_bridges() -> void:
	var bm := StandardMaterial3D.new()
	bm.albedo_color = Color("5a4a38")
	bm.roughness = 0.9
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color("6e5a42")
	for br in Terrain.bridges():
		var a: Vector2 = br["a"]
		var b: Vector2 = br["b"]
		var y: float = float(br["y"])
		var mid := (a + b) * 0.5
		var ln := a.distance_to(b)
		var ang := atan2((b - a).normalized().x, (b - a).normalized().y)
		var basis := Basis(Vector3.UP, ang)
		# настил
		var deck := MeshInstance3D.new()
		var dm := BoxMesh.new()
		dm.size = Vector3(14.0, 1.0, ln)
		deck.mesh = dm
		deck.material_override = bm
		deck.transform = Transform3D(basis, Vector3(mid.x, y - 0.5, mid.y))
		add_child(deck)
		# перила по обоим краям
		for side in [-1.0, 1.0]:
			var rail := MeshInstance3D.new()
			var rlm := BoxMesh.new()
			rlm.size = Vector3(0.4, 1.1, ln)
			rail.mesh = rlm
			rail.material_override = rm
			var off := basis * Vector3(side * 6.8, 0.0, 0.0)
			rail.transform = Transform3D(basis, Vector3(mid.x, y + 0.05, mid.y) + off)
			add_child(rail)
