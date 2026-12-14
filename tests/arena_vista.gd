extends SceneTree

# Оба уровня детализации сохраняют высоту игрового пространства.
const Vista = preload("res://arena/vista.gd")

func _initialize() -> void:
	call_deferred("_run")

func _check(scene: Node3D) -> bool:
	var ground := 0
	var woods := 0
	var sky := 0
	var lights := 0
	var ceiling := 0.0
	var limit := 0.0
	for child in scene.get_children():
		if child is WorldEnvironment:
			assert(child.environment.sky)
			sky += 1
		elif child is DirectionalLight3D:
			lights += 1
		elif child is MeshInstance3D and child.mesh is ArrayMesh and child.scale.y > 0.0:
			var points: PackedVector3Array = child.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			ground += points.size()
			for p in points:
				assert(p.is_finite())
				var r := Vector2(p.x, p.z).length()
				if r <= 1050.0:
					ceiling = maxf(ceiling, p.y)
				limit = maxf(limit, Vector2(r + 1050.0, p.y + 410.0).length())
		elif child is MultiMeshInstance3D and child.scale.y > 0.0:
			var trees: MultiMesh = child.multimesh
			woods += trees.instance_count
			for i in trees.instance_count:
				var t := trees.get_instance_transform(i)
				assert(t.is_finite())
				if Vector2(t.origin.x, t.origin.z).length() - t.basis.x.length() <= 1050.0:
					ceiling = maxf(ceiling, t.origin.y + t.basis.y.length())
	print("VISTA_METRICS ", ground, " vertices ", woods, " pines, ceiling ", ceiling, " max distance ", limit)
	assert(sky == 1 and lights == 1 and ground > 0 and woods > 0)
	assert(ceiling <= 60.0 and limit < 18000.0)
	return true

func _run() -> void:
	var outer := root.world_3d.environment
	for low in [false, true]:
		var stage := SubViewport.new()
		stage.world_3d = World3D.new()
		stage.size = Vector2i(640, 360)
		stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(stage)
		var scene := Vista.new()
		stage.add_child(scene)
		scene.setup(low)
		var camera := Camera3D.new()
		camera.far = 18000
		stage.add_child(camera)
		camera.look_at_from_position(Vector3(0, 222, 865), Vector3(0, 190, 0))
		for i in 4:
			await process_frame
		assert(root.world_3d.environment == outer and stage.world_3d.environment)
		assert(not scene.is_processing() and not scene.is_physics_processing())
		if not _check(scene):
			quit(1)
			return
		var held: WeakRef = weakref(stage.world_3d.environment)
		stage.queue_free()
		await process_frame
		await process_frame
		assert(not held.get_ref() and root.world_3d.environment == outer)
	print("ARENA_VISTA_OK")
	quit()
