extends RefCounted

# Тонкое стекло внутри выпуклых ободков. Берём исходный рисунок
# с тех же UV, отдельная копия текстуры не нужна.
const Trim25 = preload("res://showroom/relief25.gd")
const Trim30 = preload("res://showroom/relief30.gd")
const STEPS := 40
var points := PackedVector3Array()
var normals := PackedVector3Array()
var texels := PackedVector2Array()
var local := PackedVector2Array()
var indices := PackedInt32Array()

static func mount(holder: Node3D, model: Node3D, tandem: bool) -> void:
	var sheet := new()
	var texture: Texture2D
	if tandem:
		var body := model.find_child("fuselage", true, false) as MeshInstance3D
		if not body:
			return
		texture = body.mesh.surface_get_material(0).albedo_texture
		for c in Trim30.FRONT_RINGS:
			sheet._round30(Trim30.front_plane(), c, Vector2(238, 2290), 0.87)
		for c in Trim30.REAR_RINGS:
			sheet._round30(Trim30.rear_plane(), c, Vector2(2270, 3404), 0.38)
		sheet._window(Trim30.front_plane(), Trim30.LEFT_GLASS, Vector2(238, 2290), 0.84)
		sheet._window(Trim30.right_plane(), Trim30.RIGHT_GLASS, Vector2(2408, 3404), 0.55)
		sheet._window(Trim30.rear_plane(), Trim30.UPPER_GLASS, Vector2(2270, 3404), 0.42)
		sheet._window(Trim30.rear_plane(), Trim30.LOWER_GLASS, Vector2(2270, 3404), 0.42)
	else:
		var cockpit := model.get_node("vehicle#cockpit_58") as MeshInstance3D
		texture = cockpit.mesh.surface_get_material(0).albedo_texture
		for ring in Trim25.RINGS:
			var plane: Transform3D = ring[0]
			var c: Vector3 = ring[1]
			var center := Vector2(c.x, c.y)
			sheet._face(plane.scaled(Vector3.ONE * 0.001), center, c.z - 1.59, 2.1, Transform2D.IDENTITY, 512)
		sheet._pane(Trim25.LEFT.scaled(Vector3.ONE * 0.001), Rect2(104.7, 180.2, 49.9, 71.2).grow(-1.68),
				2.1, Transform2D.IDENTITY, 512)
	if texture:
		sheet._attach(holder, texture, tandem)

func _round30(plane: Transform3D, c: Vector3, origin: Vector2, height: float) -> void:
	var uv := Transform2D(Vector2.UP, Vector2.RIGHT, origin)
	var inset := 0.76 * clampf(c.z * 0.14, 0.98, 1.45)
	_face(plane, Vector2(c.x, c.y), c.z - inset, height, uv, 4096)

func _window(plane: Transform3D, box: Rect2, origin: Vector2, height: float) -> void:
	_pane(plane, box.grow(-1.18), height, Transform2D(Vector2.UP, Vector2.RIGHT, origin), 4096)

func _pane(plane: Transform3D, box: Rect2, height: float, uv: Transform2D, size: float) -> void:
	var base := points.size()
	for xy: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]:
		var pixel := box.position + xy * box.size
		points.append(plane * Vector3(pixel.x, pixel.y, height))
		normals.append(plane.basis.z.normalized())
		texels.append((uv * pixel) / size)
		# Вторая развёртка прямоугольных стёкол смещена относительно кругов.
		local.append(xy * 2.0 + Vector2(-1, 3))
	for i in [0, 1, 2, 0, 2, 3]:
		indices.append(base + i)

func _face(plane: Transform3D, center: Vector2, radius: float, height: float, uv: Transform2D, size: float) -> void:
	var base := points.size()
	for i in range(-1, STEPS):
		var xy := Vector2.ZERO if i < 0 else Vector2.from_angle(TAU * i / STEPS)
		var pixel := center + xy * radius
		points.append(plane * Vector3(pixel.x, pixel.y, height))
		normals.append(plane.basis.z.normalized())
		texels.append((uv * pixel) / size)
		local.append(xy)
		if i >= 0:
			indices.append(base)
			indices.append(base + 1 + i)
			indices.append(base + 1 + (i + 1) % STEPS)

func _attach(holder: Node3D, texture: Texture2D, tandem: bool) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = texels
	arrays[Mesh.ARRAY_TEX_UV2] = local
	arrays[Mesh.ARRAY_INDEX] = indices
	var finish := ShaderMaterial.new()
	finish.shader = preload("res://showroom/paint.gdshader")
	finish.set_shader_parameter("paint", texture)
	finish.set_shader_parameter("tandem", tandem)
	var cover := MeshInstance3D.new()
	cover.name = "Glazing"
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, finish)
	cover.mesh = mesh
	cover.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(cover)
