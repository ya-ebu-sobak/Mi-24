extends SceneTree

const Groves = preload("res://assets/scenery/groves.gd")
const Terrain = preload("res://terrain.gd")
const Heights = preload("res://height_grid.gd")
const HOUSE := Vector2(-6275, -1629)

func _initialize() -> void:
	var grid := Heights.read()
	var original := grid.duplicate()
	Terrain.set_grid(grid)
	var world := Node3D.new()
	var boxes := [[Vector3(HOUSE.x, 15, HOUSE.y), Vector3(13, 7, 11)]]
	var land := ShaderMaterial.new()
	land.shader = preload("res://landscape.gdshader")
	Groves.new().plant(world, grid, boxes, land, true)
	assert(world.get_child_count() == 0)
	var full := Groves.new()
	seed(3452)
	var expected := randi()
	seed(3452)
	full.plant(world, grid, boxes, land, false)
	assert(randi() == expected)
	assert(full._shade.has_mipmaps())
	var count := _check(world.get_node("Groves"), full)
	world.get_node("Groves").free()
	var repeat := Groves.new()
	repeat.plant(world, grid, boxes, land, false)
	assert(full._tiles == repeat._tiles and full._shade.get_data() == repeat._shade.get_data())
	world.get_node("Groves").free()
	var low := Groves.new()
	low.plant(world, grid, boxes, null, false)
	assert(low._shade == null)
	var few := _check(world.get_node("Groves"), low)
	assert(few > 0 and few < count / 2 and grid == original)
	world.free()
	print("GROVES_OK")
	quit()

func _check(stands: Node, grove: Groves) -> int:
	assert(stands.get_child_count() > 0 and stands.get_child_count() <= Groves.Chunk.CHUNKS ** 2)
	var mesh: Mesh = stands.get_child(0).multimesh.mesh
	var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var pads := Terrain.FLAT_PADS.duplicate()
	pads.append(Vector2(-Terrain.AIRBASES[0].x, Terrain.AIRBASES[0].y))
	var count := 0
	for tile: Array in grove._tiles.values():
		for form: Transform3D in tile:
			for j in range(0, vertices.size(), 4):
				var root_pos := form * vertices[j]
				var p := Vector2(root_pos.x, root_pos.z)
				# Учитываем отсечение по трём углам на видеокарте.
				var cell := (p / Terrain.SIZE + Vector2.ONE * 0.5) * Terrain.GRID_N
				var k := int(cell.x) * Groves.S + int(cell.y)
				var delta := cell - cell.floor()
				var tip := k if delta.x + delta.y <= 1.0 else k + Groves.S + 1
				if minf(grove._grid[tip], minf(grove._grid[k + 1], grove._grid[k + Groves.S])) <= 1.0:
					continue
				var h := Terrain.surface(p.x, p.y)
				if h >= 426.0:
					continue
				assert(h > 1.0 and not Terrain.is_road(p.x, p.y, 20.0))
				assert(p.distance_to(HOUSE) > 26.0)
				for pad: Vector2 in pads:
					assert(p.distance_to(pad) > 125.0)
				count += 1
	return count
