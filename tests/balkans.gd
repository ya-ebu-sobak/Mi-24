extends SceneTree

const Elevation = preload("res://balkans/elevation.gd")
const Stream = preload("res://balkans/stream.gd")
const Ring = preload("res://balkans/ring.gd")

# Перепады и на суше, и у моря. Изменение сдвига имитирует догрузку плитки.
class Hills:
	extends RefCounted
	var offset := 0.0
	var samples := 0

	func sample(lon: float, lat: float) -> float:
		samples += 1
		return offset + 450.0 + 350.0 * sin(lon * 70.0) + 150.0 * cos(lat * 112.0)

func _initialize() -> void:
	call_deferred("_run")

func _grid() -> void:
	var heights := Elevation.new()
	var area := Rect2(12, 34, 2, 1)
	var raw := PackedByteArray()
	raw.resize(12)
	var values := [200, 300, 0, 400, 500, -1]
	for i in values.size():
		raw.encode_s16(i * 2, values[i])
	assert(heights.set_grid(area, 3, 2, raw))
	assert(heights.sample(12, 35) == 200 and heights.sample(13, 34) == 500)
	assert(heights.sample(12.5, 34.5) == 350 and heights.sample(12, 34) == 400)
	assert(heights.sample(13.2, 34.5) > 0 and heights.sample(13.6, 34.5) < 0)
	assert(heights.sample(14, 34) < 0 and heights.sample(11, 35) < 0)
	# В узлах получается тот же результат, что при отдельных запросах.
	var row := PackedFloat32Array([-9, 0, 0, 0, -9])
	assert(heights.sample_node_row(12, 35, 1, row, 1, 3))
	assert(row == PackedFloat32Array([-9, 200, 300, Elevation.SEA_FLOOR, -9]))
	assert(heights.sample_node_row(12, 34, 2, row, 1, 2))
	assert(row[1] == heights.sample(12, 34) and row[2] == heights.sample(14, 34))
	var before := row.duplicate()
	assert(not heights.sample_node_row(12.5, 34, 1, row, 1, 2))
	assert(not heights.sample_node_row(12, 34.5, 1, row, 1, 2))
	assert(not heights.sample_node_row(12, 34, 0.5, row, 1, 3))
	assert(not heights.sample_node_row(12, 34, 1, row, 1, 4))
	assert(not heights.sample_node_row(12, 34, 1, row, 4, 2))
	assert(row == before)
	assert(not heights.set_grid(area, 2, 3, raw.slice(0, 11)))
	assert(not heights.set_grid(Rect2(), 3, 2, raw))
	assert(heights.sample(12, 35) == 200)
	# Размер фрагмента не определяет плотность. Даже на участке моря
	# 2×1° нужно выбирать тот же шаг, что и у полной карты.
	for density in [120, 240]:
		var w: int = 2 * density + 1
		var h: int = density + 1
		raw.resize(w * h * 2)
		raw.fill(0)
		assert(heights.set_grid(area, w, h, raw))
		for low in [false, true]:
			var world := Stream.new()
			root.add_child(world)
			world.include_water = false
			assert(world.setup(heights, low) and world.get_child_count() == 1)
			world.move_to(Vector2(13, 34.5))
			_load(world)
			assert(world._shown.size() == (4 if low else 5) + int(density == 240))
			assert(world.height_at(Vector2(13, 34.5)) == 0.0)
			world.free()

func _load(world: Stream) -> void:
	var original := world._levels[0].mesh
	var before := world.progress()
	for i in 2000:
		if world.step(1100):
			assert(world.progress() == 1.0)
			return
		assert(world.progress() >= before and world.progress() < 1.0)
		before = world.progress()
		assert(world._levels[0].mesh == original)
	assert(false, "Сборка не завершилась")

# Проверяем сам меш. У каждого внутреннего ребра должна быть встречная
# пара. Снаружи могут оставаться только рёбра периметра последнего уровня.
func _topology(world: Stream) -> void:
	var last := world._shown[-1]
	var r := last._size / 2 * last.pitch
	var min_corner := last.center - Vector2i.ONE * r
	var span := 2 * r + 1
	var edges := {}
	var seam := {}
	var contacts := 0
	var area := 0
	for i in world._shown.size():
		var ring := world._shown[i]
		assert(ring.mesh == world._levels[i].mesh)
		var arrays := ring.mesh.surface_get_arrays(0)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var ids: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var num := PackedInt32Array()
		num.resize(points.size())
		var used := PackedByteArray()
		used.resize(points.size())
		for id in ids:
			if used[id]:
				continue
			used[id] = 1
			var p := points[id]
			var local := Vector2i(roundi(p.x / Ring.UNIT), roundi(p.z / Ring.UNIT))
			var q := local + ring.center - min_corner
			var code := q.y * span + q.x
			num[id] = code
			if seam.has(code):
				var pair: Array = seam[code]
				assert(is_equal_approx(p.y, pair[0]))
				assert(normals[id].dot(pair[1]) > 0.99999)
				assert(uv[id] == pair[2])
				contacts += 1
			if maxi(absi(local.x), absi(local.y)) == ring._size / 2 * ring.pitch:
				seam[code] = [p.y, normals[id], uv[id]]
		for j in range(0, ids.size(), 3):
			var a := num[ids[j]]
			var b := num[ids[j+1]]
			var c := num[ids[j+2]]
			var cross := (b % span - a % span) * (c / span - a / span) - (c % span - a % span) * (b / span - a / span)
			assert(cross > 0)
			# Высота в центре грани равна среднему трёх её вершин.
			# Отрицательные значения в шейдере прижимаются к уровню моря.
			var p0 := points[ids[j]]
			var p1 := points[ids[j+1]]
			var p2 := points[ids[j+2]]
			var mean := (maxf(0, p0.y) + maxf(0, p1.y) + maxf(0, p2.y)) / 3.0
			var h := ring.surface_height((p0.x + p1.x + p2.x) / (3.0 * Ring.UNIT),
				(p0.z + p1.z + p2.z) / (3.0 * Ring.UNIT))
			assert(absf(h - mean) < 0.001)
			area += cross
			for k in 3:
				var start := num[ids[j+k]]
				var finish := num[ids[j+(k+1)%3]]
				var edge := (start << 32) | finish
				assert(not edges.has(edge))
				if not edges.erase((finish << 32) | start):
					edges[edge] = true
	assert(contacts == 2 * last._size * (world._shown.size() - 1))
	assert(area == 8 * r * r and edges.size() == 2 * last._size)
	for edge: int in edges:
		var a := edge >> 32
		var b := edge & 0xffffffff
		if a % span == b % span:
			assert(a % span in [0, span - 1])
		else:
			assert(a / span == b / span and a / span in [0, span - 1])

func _coverage(world: Stream, at: Vector2) -> void:
	var ring := world._shown[-1]
	var d := (Vector2(ring.center) - Vector2(at.x, -at.y) * Ring.TICKS).abs()
	var half := float(ring.pitch * ring._size / 2)
	assert((half - d.x) * world._east >= world.radius_m())
	assert((half - d.y) * Stream.METRES >= world.radius_m())
	var pos := world.local_position(at, 1700)
	assert(pos.y == 1700 and absf(pos.x) < 2000 and absf(pos.z) < 2000)

# При сдвиге часть старых отсчётов остаётся в окне. Снова читаем
# источник напрямую, чтобы обнаружить переставленные строки или столбцы.
func _heights(world: Stream) -> void:
	for ring in world._shown:
		var data: PackedVector3Array = ring.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		for i in range(0, data.size(), 13):
			var lon := (ring.center.x + data[i].x / Ring.UNIT) / Ring.TICKS
			var lat := -(ring.center.y + data[i].z / Ring.UNIT) / Ring.TICKS
			var h: float = world._source.sample(lon, lat)
			assert(absf(h - data[i].y) < 0.001)

# Обычный материал использует палитру, а шейдер обзора читает только
# прозрачность. На обоих путях береговая линия должна совпадать.
func _shore() -> void:
	var coast := Hills.new()
	coast.offset = -450
	var regular := Ring.new(Vector2i.ZERO, 20, 2, 0)
	var scenic := Ring.new(Vector2i.ZERO, 20, 2, 0, null, false)
	var layouts := {}
	for ring in [regular, scenic]:
		assert(ring.advance(coast, layouts, 0x7fffffffffffffff))
	assert(regular._vertices == scenic._vertices and regular._normals == scenic._normals)
	assert(regular._uv == scenic._uv and regular._colors != scenic._colors)
	var sea := 0
	for i in regular._colors.size():
		assert(regular._colors[i].a == scenic._colors[i].a)
		if scenic._colors[i].a == 0:
			sea += 1
	assert(sea > 0 and sea < scenic._colors.size())

func _exercise(low: bool) -> void:
	var world := Stream.new()
	var hills := Hills.new()
	root.add_child(world)
	assert(world.setup(hills, low) and not world.setup(hills))
	assert(not world.step())
	var here := Vector2(16.5, 43.44)
	world.move_to(here)
	_coverage(world, here)
	assert(not world.ready_for_view() and not world.step(0))
	_load(world)
	assert(world._shown.size() == (6 if low else 7))
	_topology(world)
	var reads := hills.samples
	for i in 15:
		world.move_to(here)
		assert(world.step())
	assert(hills.samples == reads)
	var a := world.local_position(here, 0)
	var b := world.local_position(here + Vector2(0.01, 0.01), 0)
	assert(absf(b.x - a.x - 1111.95 * cos(deg_to_rad(here.y))) < 0.5)
	assert(absf(b.z - a.z + 1111.95) < 0.5)
	# Переход через границу, отмена и повторная сборка в другом месте.
	var old := world._shown[0]
	var scale := float(world._block * world._first_step) / Ring.TICKS
	var center := Vector2(world._origin.x, -world._origin.y) / Ring.TICKS
	world.move_to(center + Vector2(2, 0) * scale)
	assert(not world.step(10) and world._shown[0] == old)
	world.move_to(here)
	assert(world.step() and world._shown[0] == old)
	for shift: Vector2 in [Vector2(2, 0), Vector2(4, -2), Vector2(2, -4), Vector2(0, 0)]:
		world.move_to(center + shift * scale)
		_load(world)
		_heights(world)
		assert(world._shown[0] != old)
	var far := Vector2(31.94, 48.93)
	for i in 14:
		var p := here.lerp(far, float(i) / 13)
		world.move_to(p)
		world.step(200)
		_coverage(world, p)
		assert(world._levels.size() == (6 if low else 7))
	_load(world)
	var h := world.height_at(far)
	hills.offset = 250
	world.refresh()
	assert(not world.step(50))
	hills.offset = 500
	world.refresh()
	_load(world)
	assert(absf(world.height_at(far) - h - 500) < 0.001)
	_heights(world)
	_topology(world)
	world.free()

func _run() -> void:
	_grid()
	_shore()
	_exercise(false)
	_exercise(true)
	print("BALKANS_OK")
	quit()
