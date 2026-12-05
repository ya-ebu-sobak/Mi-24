extends Node3D
# Декорации: небо, солнце, рельеф, площадка, деревья, здания.
# Только построение сцены, никакой логики; детерминировано по seed,
# чтобы в мультиплеере у всех клиентов мир был одинаковый.

const Terrain = preload("res://terrain.gd")

var rng := RandomNumberGenerator.new()

func tcol(h: float) -> Color:
	var c := Color("61753f").lerp(Color("8a7a58"), clampf(h / 28.0, 0.0, 1.0))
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
	env.fog_density = 0.0004
	env.fog_sky_affect = 0.4
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	add_child(sun)
	# рельеф
	var n := 160
	var size := 8000.0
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
	tmm.instance_count = 900
	for i in 900:
		var p := Vector2(rng.randf_range(-2800, 2800), rng.randf_range(-2800, 2800))
		while p.length() < 90.0:
			p = Vector2(rng.randf_range(-2800, 2800), rng.randf_range(-2800, 2800))
		var s := rng.randf_range(0.7, 1.7)
		tmm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3(s, s, s)), Vector3(p.x, Terrain.height(p.x, p.y) + 4.5 * s, p.y)))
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
		var p := Vector2(rng.randf_range(-1800, 1800), rng.randf_range(-1800, 1800))
		while p.length() < 120.0:
			p = Vector2(rng.randf_range(-1800, 1800), rng.randf_range(-1800, 1800))
		var sc := Vector3(rng.randf_range(8, 26), rng.randf_range(5, 16), rng.randf_range(8, 26))
		bmm.set_instance_transform(i, Transform3D(Basis().scaled(sc), Vector3(p.x, Terrain.height(p.x, p.y) + sc.y * 0.5 - 1.0, p.y)))
		bmm.set_instance_color(i, Color.from_hsv(rng.randf_range(0.08, 0.14), 0.12, rng.randf_range(0.5, 0.75)))
	var bmi := MultiMeshInstance3D.new()
	bmi.multimesh = bmm
	var bm := StandardMaterial3D.new()
	bm.vertex_color_use_as_albedo = true
	bmi.material_override = bm
	add_child(bmi)
