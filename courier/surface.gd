extends RefCounted
# Один адаптер на весь дорожный меш. Профиль задаёт путь, а приподнятые
# обочины и дополнительные срезы на склонах берём с видимых треугольников.
var _surface: TriangleMesh

func _init(mesh: Mesh) -> void:
	if mesh and mesh.get_surface_count() > 0:
		_surface = mesh.generate_triangle_mesh()

func _height(p: Vector3) -> float:
	var hit := _surface.intersect_segment(p + Vector3.UP * 3.0, p - Vector3.UP * 3.0)
	return NAN if hit.is_empty() else hit.position.y

# Колёсная база и колея в метрах. Горизонтальные координаты маршрута не меняем.
func fit(pose: Transform3D, wheelbase: float, track := 1.72) -> Transform3D:
	if not _surface or not (wheelbase > 0.0 and track > 0.0 and is_finite(wheelbase + track)):
		return pose
	var front := -pose.basis.z * (wheelbase * 0.5)
	var right := pose.basis.x * (track * 0.5)
	var a := _height(pose.origin + front - right)
	var b := _height(pose.origin + front + right)
	var c := _height(pose.origin - front - right)
	var d := _height(pose.origin - front + right)
	# Упрощённый меш оставляет зазоры между торцами дорог. Три опоры
	# задают плоскость, с меньшим числом сохраняем наклон профиля.
	if is_nan(a):
		a = b + c - d
	elif is_nan(b):
		b = a + d - c
	elif is_nan(c):
		c = a + d - b
	elif is_nan(d):
		d = b + c - a
	if is_nan(a + b + c + d):
		var y := _height(pose.origin)
		if is_finite(y):
			pose.origin.y = y
		return pose
	pose.origin.y = (a + b + c + d) * 0.25
	front.y = (a + b - c - d) * 0.25
	right.y = (b + d - a - c) * 0.25
	pose.basis = Basis.looking_at(front, right.cross(front))
	return pose
