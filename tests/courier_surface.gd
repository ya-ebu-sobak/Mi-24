extends SceneTree

const Terrain = preload("res://terrain.gd")
const Heights = preload("res://height_grid.gd")
const Road = preload("res://road_mesh.gd")
const Route = preload("res://courier/route.gd")
const Surface = preload("res://courier/surface.gd")

func _initialize() -> void:
	Terrain.set_grid(Heights.read())
	var route := Route.new()
	var empty := Surface.new(null)
	assert(empty.fit(Transform3D.IDENTITY, 4) == Transform3D.IDENTITY)
	for detailed in [false, true]:
		var mesh := Road.generate(detailed)
		var road := Surface.new(mesh)
		var faces := mesh.generate_triangle_mesh()
		var outside := Transform3D(Basis.IDENTITY, Vector3(15000, 42, 15000))
		assert(road.fit(outside, 4) == outside)
		for dims: Vector2 in [Vector2(4, 1.769), Vector2(3.30, 1.621), Vector2(3.72, 1.747)]:
			for u in [3, 4]:
				assert(route.plan(u, 7 - u, PackedInt32Array(), {"wheelbase": dims.x}))
				# Переход с приподнятой дороги на мост и обратно в обоих направлениях.
				for f in [0.27, 0.45, 0.67, 0.82]:
					var t: float = route.duration * (f if u == 4 else 1.0 - f)
					var src: Transform3D = route.sample(t).pose
					var pose := road.fit(src, dims.x, dims.y)
					assert(pose.is_finite() and is_equal_approx(pose.basis.determinant(), 1.0))
					assert(pose.origin.x == src.origin.x and pose.origin.z == src.origin.z)
					if f == 0.27:
						assert(pose.origin.y - src.origin.y > 0.20)
					if f == 0.45:
						assert(absf(pose.origin.y - src.origin.y) < 0.002)
					for x in [-0.5, 0.5]:
						for z in [-0.5, 0.5]:
							var wheel := pose * Vector3(x * dims.y, 0, z * dims.x)
							var hit := faces.intersect_segment(wheel + Vector3.UP, wheel - Vector3.UP)
							assert(not hit.is_empty() and absf(hit.position.y - wheel.y) < 0.005)
					assert(src == route.sample(t).pose)
		if not detailed:
			_seam(route, road, faces)
	print("COURIER_SURFACE_OK")
	quit()

# На простой развилке между торцами нет треугольника под одним колесом.
# Оставшиеся три колеса удерживают кузов у приподнятого края.
func _seam(route: Route, road: Surface, faces: TriangleMesh) -> void:
	assert(route.plan(12, 23, PackedInt32Array([33])))
	var src: Transform3D = route.sample(160.97).pose
	var pose := road.fit(src, 4.0, 1.769)
	assert(pose.origin.y - src.origin.y > 0.10)
	var count := 0
	for x in [-0.8845, 0.8845]:
		for z in [-2, 2]:
			var wheel := pose * Vector3(x, 0, z)
			var hit := faces.intersect_segment(wheel + Vector3.UP, wheel - Vector3.UP)
			if not hit.is_empty():
				assert(absf(hit.position.y - wheel.y) < 0.005)
				count += 1
	assert(count == 3)
