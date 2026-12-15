extends RefCounted

# Декоративные рощи. Не участвуют в столкновениях и не используют генератор мира.

const Terrain = preload("res://terrain.gd")
const Chunk = preload("res://terrain_mesh.gd")
const N := Terrain.GRID_N
const S := N + 1
const STEP := Terrain.SIZE / N
const MAP := N * 3
const ROTATIONS := 12
const STAMP := 13
const GROUPS := [
	Vector2(-73, -15), Vector2(-48, -11), Vector2(-51, 13),
	Vector2(-24, 28), Vector2(-15, 2), Vector2(1, -23),
	Vector2(11, 11), Vector2(32, -6), Vector2(31, -31),
	Vector2(53, -35), Vector2(55, -5), Vector2(75, 17)
]
var _grid: PackedFloat32Array
var _shade: Image
var _stamps: Array[Image] = []
var _masks: Array[Image] = []
var _forms: Array[Basis] = []
var _rng := RandomNumberGenerator.new()
var _tiles := {}

func plant(world: Node3D, grid: PackedFloat32Array, boxes: Array, ground: ShaderMaterial, simple: bool) -> void:
	if simple or grid.size() != S * S:
		return
	_grid = grid.duplicate()
	if ground:
		_shade = Image.create_empty(MAP, MAP, false, Image.FORMAT_R8)
	for j in ROTATIONS:
		var scale := Vector3(0.73 + 0.084 * ((j * 3) % 5), 1.0, 0.83 + 0.056 * ((j * 5) % 7))
		_forms.append(Basis(Vector3.UP, TAU * j / ROTATIONS) * Basis.from_scale(scale))
		if ground:
			_stamp(j)
	_rng.seed = 41866
	for i in 2070 if ground else 1060:
		var pix := Vector2i(_rng.randi_range(95, MAP - 95), _rng.randi_range(95, MAP - 95))
		_place(pix)
	# Часть рощ вдоль обеих рек и озёр. Точный берег отсечёт шейдер по сетке.
	for side: float in [-1.0, 1.0]:
		for i in 58 if ground else 30:
			var d := _rng.randf_range(-8350.0, 8350.0)
			var gap := side * _rng.randf_range(153.0, 253.0)
			_edge(Vector2(Terrain._river1_x(d) + gap, d), 3)
			_edge(Vector2(d, Terrain._river2_z(d) + gap), 0)
	for lake: Dictionary in Terrain.LAKES:
		for j in 7:
			var a := TAU * (j + _rng.randf_range(-0.23, 0.34)) / 7.0
			var gap := float(lake.r) * _rng.randf_range(0.38, 0.59)
			_edge(Vector2(lake.c) + Vector2.from_angle(a) * gap, roundi((PI * 0.5 - a) * ROTATIONS / TAU))
	_edge(Terrain.BASE + Vector2(325, -129), 1)
	_edge(Terrain.BASE + Vector2(519, 246), 5)
	# Между отметками профиля не больше PROFILE_STEP. Расширяем просеку
	# на полшага выборки, чтобы не оставлять деревьев и в середине отрезка.
	var margin := maxf(Terrain.ROAD_HALF, Terrain.BRIDGE_HALF) + 12.0
	for profile: Dictionary in Terrain.profiles():
		var points: PackedVector2Array = profile.pts
		for i in range(0, points.size(), 6):
			_clear(points[i], margin + Terrain.PROFILE_STEP * 3.0)
		_clear(points[points.size() - 1], margin)
	for pad: Vector2 in Terrain.FLAT_PADS:
		_clear(pad, 125.0)
	_clear(Vector2(-Terrain.AIRBASES[0].x, Terrain.AIRBASES[0].y), 125.0)
	for box: Array in boxes:
		var center: Vector3 = box[0]
		var half: Vector3 = box[1]
		_clear(Vector2(center.x, center.z), maxf(half.x, half.z) + 14.0)
	# Отдельный MultiMesh для каждого участка. Отсечение по дальности
	# происходит за пределами видимости крон даже на диагонали участка.
	var container := Node3D.new()
	container.name = "Groves"
	var foliage := _cluster(ground != null)
	for list: Array in _tiles.values():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = foliage
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i])
		var stand := MultiMeshInstance3D.new()
		stand.multimesh = mm
		stand.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		stand.extra_cull_margin = 170.0
		stand.visibility_range_end = 7840.0
		container.add_child(stand)
	world.add_child(container)
	if ground:
		_shade.generate_mipmaps()
		ground.set_shader_parameter("grove_shade", ImageTexture.create_from_image(_shade))

func _edge(p: Vector2, direction: int) -> void:
	var pixel := Vector2i(((p / Terrain.SIZE + Vector2.ONE * 0.5) * MAP).floor())
	_place(pixel, posmod(direction + _rng.randi_range(-1, 1) + 6 * (_rng.randi() % 2), ROTATIONS))

func _place(pixel: Vector2i, angle := -1) -> void:
	var idx := (pixel.x / 3) * S + pixel.y / 3
	var h := _grid[idx]
	if h < 1.3 or h > 380.0:
		return
	var size := 0.92
	if angle < 0:
		angle = _rng.randi_range(0, ROTATIONS - 1)
		size = 1.0
	var form := _forms[angle]
	form.y *= size * _rng.randf_range(14.0, 23.0)
	var p := (Vector2(pixel) + Vector2.ONE * 0.5) * (Terrain.SIZE / MAP) - Vector2.ONE * (Terrain.SIZE * 0.5)
	var key := pixel / (Chunk.CELLS * 3)
	if not _tiles.has(key):
		_tiles[key] = []
	_tiles[key].append(Transform3D(form, Vector3(p.x, h, p.y)))
	if _shade:
		_shade.blit_rect_mask(_stamps[angle], _masks[angle], Rect2i(0, 0, STAMP, STAMP), pixel - Vector2i.ONE * (STAMP / 2))

# Для каждого поворота готовим мягкую тень один раз. Пустые пиксели
# по краям не стирают тень соседней группы.
func _stamp(id: int) -> void:
	var chip := Image.create_empty(STAMP, STAMP, false, Image.FORMAT_R8)
	var mask := Image.create_empty(STAMP, STAMP, false, Image.FORMAT_LA8)
	for pt: Vector2 in GROUPS:
		var offset := _forms[id] * Vector3(pt.x, 0.0, pt.y)
		var p := Vector2.ONE * (STAMP / 2) + Vector2(offset.x, offset.z) / (Terrain.SIZE / MAP)
		var k := Vector2i(p.round())
		for i in range(k.x - 1, k.x + 2):
			for j in range(k.y - 1, k.y + 2):
				var d := p.distance_squared_to(Vector2(i, j))
				var strength := 1.0 - smoothstep(0.04, 1.77, d)
				if strength > chip.get_pixel(i, j).r:
					chip.set_pixel(i, j, Color(strength, 0, 0))
					mask.set_pixel(i, j, Color.WHITE)
	_stamps.append(chip)
	_masks.append(mask)

# В копии высот помечаем общую точку двух треугольников. На исходную
# сетку дорог и рельефа эти отметки не попадают.
func _clear(p: Vector2, radius: float) -> void:
	var start := Vector2i(((p + Vector2.ONE * (Terrain.SIZE * 0.5 - radius)) / STEP).floor())
	var stop := Vector2i(((p + Vector2.ONE * (Terrain.SIZE * 0.5 + radius)) / STEP).floor())
	for x in range(start.x, stop.x + 1):
		for z in range(start.y, stop.y + 1):
			_grid[(x + 1) * S + z] = -10000.0
	if _shade:
		_shade.fill_rect(Rect2i((start - Vector2i.DOWN) * 3, (stop + Vector2i.ONE * 2 - start) * 3), Color.BLACK)

# У четырёх вершин ели общий корень. Высоту храним в y.
func _cluster(full: bool) -> ArrayMesh:
	_rng.seed = 5371
	var vertices := PackedVector3Array()
	var coords := PackedVector2Array()
	var indices := PackedInt32Array()
	for pt: Vector2 in GROUPS:
		var lift := _rng.randf_range(0.76, 1.18)
		var offset := _rng.randf_range(0.0, TAU)
		for n in _rng.randi_range(5, 10) if full else 3:
			var p := pt + Vector2.from_angle(offset + n * 2.4) * sqrt(n) * 5.35
			var j := vertices.size()
			var tree := Vector3(p.x, lift * _rng.randf_range(0.69, 1.08), p.y)
			for uv in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]:
				vertices.append(tree)
				coords.append(uv)
			indices.append_array([j, j + 1, j + 2, j, j + 2, j + 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = coords
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var paint := ShaderMaterial.new()
	paint.shader = preload("res://assets/scenery/grove.gdshader")
	var heights := Image.create_from_data(S, S, false, Image.FORMAT_RF, _grid.to_byte_array())
	paint.set_shader_parameter("detailed", full)
	if full:
		paint.set_shader_parameter("needles", load("res://assets/scenery/needle.png"))
	paint.set_shader_parameter("extent", Terrain.SIZE)
	paint.set_shader_parameter("grid", ImageTexture.create_from_image(heights))
	mesh.surface_set_material(0, paint)
	return mesh
