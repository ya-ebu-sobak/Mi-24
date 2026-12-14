extends SceneTree

const Vista = preload("res://arena/vista.gd")
const Basin = preload("res://arena/basin.gd")
const Shore = preload("res://arena/shore.gd")
const Village = preload("res://arena/village.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var route := []
	for simple in [false, true]:
		var view := SubViewport.new()
		view.size = Vector2i(320, 180)
		view.world_3d = World3D.new()
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(view)
		var scene := Vista.new()
		view.add_child(scene)
		scene.setup(simple)
		var camera := Camera3D.new()
		camera.far = 18000
		view.add_child(camera)
		camera.look_at_from_position(Vector3(-270, 140, 360), Village.harbor())
		for i in 3:
			await process_frame
		var coast := scene._shore
		assert(not coast.is_processing() and not coast.is_physics_processing())
		if not _road(coast):
			quit(1)
			return
		var positions := []
		for t in [0.0, 45.0, 81.0, 114.0, 195.0, 11400.0]:
			scene.at(t)
			var pose := coast._ferry.transform
			positions.append(pose)
			assert(pose.origin.x < -400 and pose.origin.y == 0)
			if t == 81.0 or t == 195.0:
				assert(not coast._foam.visible)
				assert(pose.origin.is_equal_approx(coast._finish if t == 81.0 else coast._start))
			else:
				assert(coast._foam.visible)
			# При перемотке и повторном открытии фаза определяется только временем.
			scene.at(71.0)
			scene.at(t)
			assert(coast._ferry.transform == pose)
			if DisplayServer.get_name() != "headless":
				for i in coast._cars.instance_count:
					assert(coast._cars.get_instance_transform(i).is_equal_approx(Shore.vehicle(i, t)))
		assert(positions[0] == positions[-1])
		if simple:
			assert(positions == route)
		else:
			route = positions
		var held: WeakRef = weakref(coast._cars)
		view.queue_free()
		await process_frame
		await process_frame
		assert(not held.get_ref())
	print("ARENA_SHORE_OK")
	quit()

func _road(coast: Shore) -> bool:
	var axis: Array = Basin.ISLANDS[0]
	var line := PackedVector3Array()
	for i in 256:
		var a := TAU * i / 256.0
		line.append(Village.road(a, 0).origin)
		for edge: float in [-Village.WIDTH, Village.WIDTH]:
			var p := Village.road(a, edge).origin
			var q := (Vector2(p.x, p.z) - Vector2(axis[0])).rotated(-axis[3])
			var r := (q / Vector2(axis[1])).length()
			assert(r > 0.38 and r < 0.825 and p.y > Basin.TERRACE)
	# Ни один дом не перекрывает дорогу.
	for lot in Village.LOTS:
		var inv := Village.road(deg_to_rad(lot[0]), lot[1]).affine_inverse()
		for p in line:
			var q: Vector3 = inv * p
			var d := Vector2(maxf(0, absf(q.x) - lot[2] * 0.5), maxf(0, absf(q.z) - lot[4] * 0.5))
			assert(d.length() > Village.WIDTH + 1.0)
	assert(Shore.vehicle(0, 0) == Shore.vehicle(0, 4))
	var slow := INF
	var fast := 0.0
	for i in 404:
		var t := 0.25 * i
		var p := Shore.vehicle(0, t).origin
		var v := p.distance_to(Shore.vehicle(0, t + 0.25).origin) * 4
		assert(v < 14.0 and coast._cars.custom_aabb.has_point(p))
		if t > 12.0 and t < 93.0:
			slow = minf(slow, v)
			fast = maxf(fast, v)
	assert(slow > 3.0 and slow < 5.0 and fast > 11.0)
	return true
