extends SceneTree

const World = preload("res://world.gd")
const Terrain = preload("res://terrain.gd")
const Pads = preload("res://assets/scenery/pads.gd")
const Foothills = preload("res://assets/scenery/foothills.gd")
const Scenery = preload("res://scenery.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var world := World.new()
	root.add_child(world)
	world.set_process(false)
	world.build(12345)
	var state := world.rng.state
	var grass := Scenery.enabled("ground")
	var args := OS.get_cmdline_user_args()
	assert(world.has_node("Bridges") == grass)
	assert(world.has_node("Groves") == not args.has("--simple-trees"))
	var texture := _check_light(world, grass)
	_check_skyline(world.get_node("Foothills").mesh, not grass)
	var pads := world.get_node("LandingPads") as MeshInstance3D
	assert(pads.material_override.get_shader_parameter("grain") == texture)
	_check_markings(pads.mesh)
	_check_towns(world, grass and not args.has("--simple-buildings"))
	assert(world.rng.state == state)
	world.free()
	await process_frame
	print("DAYLIGHT_OK")
	quit()

func _check_light(world: World, grass: bool) -> Texture2D:
	var sky: ShaderMaterial
	var sun: DirectionalLight3D
	var water: ShaderMaterial
	for node in world.get_children():
		if node is WorldEnvironment:
			sky = node.environment.sky.sky_material
			assert(node.environment.fog_sky_affect == 0.0)
		if node is DirectionalLight3D:
			sun = node
		if node is MeshInstance3D and node.mesh is PlaneMesh:
			assert(is_equal_approx(node.position.y, Terrain.WATER_LEVEL))
			water = node.mesh.material
	assert(sky and sun and water)
	var hills: ShaderMaterial = world.get_node("Foothills").material_override
	var grain: ImageTexture = sky.get_shader_parameter("grain")
	assert(grain and grain == hills.get_shader_parameter("grain"))
	assert(sky.get_shader_parameter("clear_sky") == not Scenery.enabled("clouds"))
	for mat: ShaderMaterial in [sky, hills, water]:
		var light: Vector3 = mat.get_shader_parameter("sunlight")
		assert(light.is_equal_approx(sun.basis.z))
	for mat: ShaderMaterial in [sky, hills]:
		assert(mat.get_shader_parameter("simple") == not grass)
	if Scenery.enabled("water"):
		assert(water.get_shader_parameter("grain") == grain)
		var heights: Texture2D = water.get_shader_parameter("heights")
		assert(heights.get_width() == Terrain.GRID_N + 1)
		assert(heights.get_height() == heights.get_width())
	else:
		assert(water.shader == preload("res://water_simple.gdshader"))
		assert(water.get_shader_parameter("heights") == null)
	return grain

func _check_skyline(mesh: ArrayMesh, simple: bool) -> void:
	var data := mesh.surface_get_arrays(0)
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
	assert(normals.size() == points.size())
	assert(points == Foothills.new().build(simple).surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
	var expected := 0
	for band: Array in Foothills.BELTS:
		var columns: int = band[3]
		var rows: int = band[4]
		expected += columns / 2 * (1 + rows * 2 / 3) if simple else columns * (1 + rows)
	assert(points.size() == expected)
	for i in points.size():
		var p := points[i]
		assert(Vector2(p.x, p.z).length() > Terrain.SEA_END)
		assert(p.is_finite() and absf(normals[i].length() - 1.0) < 0.001)

func _check_markings(mesh: Mesh) -> void:
	var seen := {}
	var vertices: PackedVector3Array = mesh.get_faces()
	for i in range(0, vertices.size(), 3):
		var a := vertices[i]
		var b := vertices[i + 1]
		var c := vertices[i + 2]
		var normal := (c - a).cross(b - a).normalized()
		if normal.y < 0.5:
			continue # Торец уходит под землю.
		var p := (a + b + c) / 3.0
		var offset := p.y - Terrain.surface(p.x, p.z)
		assert(offset > 0.15 and offset < 0.30)
		for v: Vector3 in [a, b, c]:
			var pos := Vector2(v.x, v.z)
			if pos in Pads.centers():
				seen[pos] = true
	assert(seen.size() == 5)

func _check_towns(world: World, detailed: bool) -> void:
	var old := world.building_boxes.size()
	var sites := preload("res://campaign.gd").new()._default_structures()
	var original := sites.duplicate(true)
	world.spawn_structures(sites)
	assert(sites == original)
	assert(world._structs_root.has_node("Forecourt") == detailed)
	assert(world._structs_root.has_node("Foundations"))
	var colors := {}
	for node in world._structs_root.get_children():
		if not node is MeshInstance3D or not node.mesh is BoxMesh:
			continue
		if detailed:
			colors[node.material_override] = true
		var p: Vector2 = Vector2(node.position.x, node.position.z)
		var half := Vector2(node.mesh.size.x, node.mesh.size.z) * 0.5
		var bounds := World._foundation_range(p, half)
		var floor_y: float = node.position.y - node.mesh.size.y / 2.0
		assert(absf(bounds[1] - floor_y - 0.18) < 0.001)
		for center: Vector2 in Pads.centers():
			var separation := (p - center).abs() - half
			assert(separation.max(Vector2.ZERO).length() >= 14.0)
			if p.distance_to(center) <= 50.0:
				assert(not Terrain.is_road(p.x, p.y, Terrain.ROAD_HALF + half.length()))
	if detailed:
		assert(colors.size() == 2)
	world.spawn_structures([])
	assert(world._structs_root.get_child_count() == 0)
	assert(world.building_boxes.size() == old)
