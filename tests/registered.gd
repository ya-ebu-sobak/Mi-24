extends SceneTree

# Сопоставляем реестр с настоящими мешами, в том числе в сборке без исходных моделей.
const Regions = preload("res://tools/gallery/regions.gd")
const Glass = preload("res://showroom/glazing.gd")
const Trim25 = preload("res://showroom/relief25.gd")
const Trim30 = preload("res://showroom/relief30.gd")
const CORNERS := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]

func _initialize() -> void:
	assert(Regions.PARTS.size() == 193)
	var body := Node3D.new()
	Trim25.build(body)
	_check_relief("S25", body.get_node("Relief"))
	body.free()
	body = Node3D.new()
	Trim30.build(body)
	_check_relief("S30-F", body.get_node("Relief/Front"))
	_check_relief("S30-R", body.get_node("Relief/Rear"))
	body.free()
	_check_glass(false)
	_check_glass(true)
	print("REGISTERED_OK")
	quit()

func _check_relief(seat: String, item: MeshInstance3D) -> void:
	var points: PackedVector3Array = item.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var spans := []
	var side := 512 if seat == "S25" else 4096
	for ordinal in range(1, Regions.SEATS[seat] + 1):
		var id := "%s-%02d" % [seat, ordinal]
		var row: Array = Regions.PARTS[id]
		assert(row.size() == (5 if ordinal <= 13 else 4), id)
		var ink: Vector4 = row[Regions.INK]
		assert(ink.x >= 0 and ink.y >= 0 and ink.z <= side and ink.w <= side, id)
		assert(ink.x < ink.z and ink.y < ink.w, id)
		var span: Vector2i = row[Regions.SPAN]
		assert(span.x >= 0 and span.y > 0 and span.x + span.y <= points.size(), id)
		var low := points[span.x]
		var high := low
		for k in range(span.x, span.x + span.y):
			assert(points[k].is_finite(), id)
			low = low.min(points[k])
			high = high.max(points[k])
		assert(low.distance_to(Vector3(row[Regions.LO]) * 0.000001) < 0.000003, id)
		assert(high.distance_to(Vector3(row[Regions.HI]) * 0.000001) < 0.000003, id)
		spans.append(span)
	# У S25 до ободков идут внешние края, после них крепёж.
	spans.sort()
	var cursor := 294 if side == 512 else 0
	for span: Vector2i in spans:
		assert(span.x == cursor, seat)
		cursor += span.y
	assert(cursor == (5574 if side == 512 else points.size()), seat)

func _check_glass(tandem: bool) -> void:
	var holder := Node3D.new()
	var body := Node3D.new()
	var item := MeshInstance3D.new()
	item.name = "fuselage" if tandem else "vehicle#cockpit_58"
	var surface := StandardMaterial3D.new()
	surface.albedo_texture = GradientTexture1D.new()
	var box := BoxMesh.new()
	box.material = surface
	item.mesh = box
	body.add_child(item)
	Glass.mount(holder, body, tandem)
	var cover := holder.get_node("Glazing") as MeshInstance3D
	var arrays := cover.mesh.surface_get_arrays(0)
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var local: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	assert(uv.size() == (1798 if tandem else 976))
	assert(uv.size() == local.size() and vertices.size() == uv.size())
	var cursor := 0
	var circles := 11 if tandem else 12
	for round_shape in [true, false]:
		for seat in (["S30-F", "S30-R"] if tandem else ["S25"]):
			for j in (range(circles) if round_shape else range(circles, 13)):
				var id := "%s-%02d" % [seat, j + 1]
				var row: Array = Regions.PARTS[id]
				var ink: Vector4 = row[Regions.INK]
				var mask: Vector4 = row[Regions.GLASS]
				assert(mask.x > ink.x and mask.y > ink.y and mask.z < ink.z and mask.w < ink.w, id)
				var lo := Vector2(mask.x, mask.y)
				var size := Vector2(mask.z, mask.w) - lo
				assert(size.x > 0.0 and size.y > 0.0, id)
				var bounds := AABB(Vector3(row[Regions.LO]) * 0.000001,
						Vector3(row[Regions.HI] - row[Regions.LO]) * 0.000001)
				for k in (81 if round_shape else 4):
					var xy := Vector2.ZERO
					var expected := Vector2.ZERO
					if round_shape:
						if k > 0:
							xy = Vector2.from_angle(TAU * ((k - 1) % 40) / 40.0)
							if k < 41:
								xy *= 0.5
						expected = xy
					else:
						xy = CORNERS[k]
						expected = xy + Vector2(0, 4)
					var direction := Vector2(xy.y, -xy.x) if tandem else xy
					var pixel := lo + (direction + Vector2.ONE) * size * 0.5
					assert((uv[cursor] * (4096 if tandem else 512)).distance_to(pixel) < 0.00055, id)
					assert(local[cursor].distance_to(expected) < 0.00001, id)
					assert(bounds.grow(0.000003).has_point(vertices[cursor]), id)
					cursor += 1
	assert(cursor == uv.size())
	holder.free()
	body.free()
