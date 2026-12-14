extends Node3D

# Декорации движутся только по часам арены, в том числе после паузы
# или при переходе зрителя к уже начатому заезду.
const Village = preload("res://arena/village.gd")
const Shape = preload("res://arena/village_mesh.gd")
const Basin = preload("res://arena/basin.gd")
const LAP := 101.0
const CROSSING := 114.0
const BERTH := 17.0
const PAINT := [Color("ffbf53"), Color("d4613d"), Color("e7ebe7"), Color("8db8c3"), Color("93c6bd"), Color("e7d1ad")]
var _cars := MultiMesh.new()
var _ferry: MeshInstance3D
var _foam: MeshInstance3D
var _water: ShaderMaterial
var _start: Vector3
var _finish: Vector3
var _track: Basis
var _elapsed := -INF

func setup(simple: bool, paint: ShaderMaterial, wake: ShaderMaterial, basin: Basin, sun: Vector3) -> void:
	var town := Village.new()
	town.build(basin, sun, simple)
	var mesh := town.mesh()
	_place(mesh, paint)
	if not simple:
		_place(mesh, paint).scale.y = -1.0
	var quay := Village.harbor()
	var z := Village.direction()
	var x := Vector3.UP.cross(z)
	_track = Basis(x, Vector3.UP, z)
	_start = quay + z * (Village.PORT_PIER + BERTH)
	_finish = Village.SOUTH - z * (Village.SOUTH_PIER + BERTH)
	_start.y = 0.0
	_finish.y = 0.0
	var far_side := Village.new()
	far_side.landing(Village.SOUTH, Village.SOUTH - z * Village.SOUTH_PIER)
	_place(far_side.mesh(), paint)
	_cars.transform_format = MultiMesh.TRANSFORM_3D
	_cars.use_custom_data = true
	_cars.mesh = _van(simple)
	# Машины всегда остаются на острове. Границы группы не требуют пересчёта.
	_cars.custom_aabb = mesh.get_aabb()
	_cars.instance_count = PAINT.size()
	for i in _cars.instance_count:
		_cars.set_instance_custom_data(i, PAINT[i])
	var traffic := MultiMeshInstance3D.new()
	traffic.multimesh = _cars
	traffic.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	traffic.material_override = paint
	add_child(traffic)
	_ferry = _place(_boat(simple), paint)
	_water = wake
	var plane := PlaneMesh.new()
	plane.size = Vector2(60.0, 76.0)
	_foam = _place(plane, wake)
	at(0.0)

func _place(mesh: Mesh, paint: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = paint
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node

# Плавный выезд, равномерное движение, мягкое торможение у причала.
static func _travel(t: float, run: float, ramp: float) -> float:
	var left := maxf(0.0, t)
	if left < ramp:
		return left * left / (2 * ramp * (run - ramp))
	if left > run - ramp:
		var remaining := maxf(0.0, run - left)
		return 1.0 - remaining * remaining / (2 * ramp * (run - ramp))
	return (left - ramp * 0.5) / (run - ramp)

# На одинаковый угол в тесном повороте приходится меньше метров пути.
static func vehicle(i: int, seconds: float) -> Transform3D:
	var direction := 1.0 if i % 2 == 0 else -1.0
	var t := fposmod(seconds + i * (LAP / PAINT.size()), LAP)
	var angle := deg_to_rad(Village.PORT) + direction * TAU * _travel(t - 4.0, LAP - 4.0, 6.6)
	var size := Vector3(1.47, 1.28, 1.05) if i % 3 == 0 else Vector3.ONE
	# В узком повороте передний и задний углы кузова уходят наружу.
	# Смещение к центру дуги больше у длинного автобуса и исчезает на прямой.
	var bend := cos(angle) * size.x
	var pose := Village.road(angle, -direction * 1.59 - 0.10 * bend * bend)
	pose.basis = pose.basis.scaled_local(size * Vector3(direction, 1, direction))
	return pose

func at(seconds: float) -> void:
	if _elapsed == seconds:
		return
	_elapsed = seconds
	for i in _cars.instance_count:
		_cars.set_instance_transform(i, vehicle(i, seconds))
	var tide := fposmod(seconds + 36.0, CROSSING * 2.0)
	var forward := tide < CROSSING
	var passage := fposmod(tide, CROSSING) - 10.0
	var f := _travel(passage, CROSSING - 10.0, 17.0)
	var p := _start.lerp(_finish, f if forward else 1.0 - f)
	_ferry.transform = Transform3D(_track, p)
	var stern := _track.z * (-1 if forward else 1)
	_foam.transform = Transform3D(Basis(Vector3.UP.cross(stern), Vector3.UP, stern),
			p + stern * 41.0 + Vector3.UP * 0.28)
	var strength := clampf(minf(passage, CROSSING - 10.0 - passage) / 17.0, 0.0, 1.0)
	_foam.visible = strength > 0.0
	_water.set_shader_parameter("speed", strength)
	_water.set_shader_parameter("length_m", minf(76.0, f * _start.distance_to(_finish) + 10.0))

func _van(simple: bool) -> Mesh:
	var s := Shape.new()
	var base := Transform3D.IDENTITY
	s.ground(base.translated(Vector3.UP * 0.038), 4.9, 2.0, Color("312f32"), Shape.PLAIN)
	s.block(base.translated(Vector3.UP * 0.24), Vector3(4.95, 0.96, 2.01), Color.WHITE, Shape.PAINT)
	s.block(base.translated(Vector3(-0.35, 1.20, 0)), Vector3(3.93, 0.69, 1.88), Color("22384a"))
	s.block(base.translated(Vector3(-0.35, 1.89, 0)), Vector3(3.99, 0.15, 1.92), Color.WHITE, Shape.PAINT)
	for x in [-1.56, 1.56]:
		s.block(base.translated(Vector3(x, 0, 0)), Vector3(0.66, 0.57, 2.13), Color("27282b"))
	if not simple:
		for x in [-1.3, 0.4]:
			s.block(base.translated(Vector3(x, 1.2, 0)), Vector3(0.13, 0.69, 1.93), Color.WHITE, Shape.PAINT)
		for z in [-0.71, 0.71]:
			s.block(base.translated(Vector3(2.49, 0.77, z)), Vector3(0.09, 0.27, 0.49), Color("fff0c1"))
			s.block(base.translated(Vector3(-2.49, 0.77, z)), Vector3(0.09, 0.23, 0.38), Color("d43a2a"))
	return s.mesh()

func _boat(simple: bool) -> Mesh:
	var s := Shape.new()
	var base := Transform3D.IDENTITY
	var blue := Color("124967")
	var white := Color("fff6df")
	var glass := Color("274554")
	var orange := Color("ff902e")
	s.block(base, Vector3(9.8, 1.3, 24.0), blue)
	s.block(base.translated(Vector3.UP * 1.3), Vector3(9.9, 0.42, 24.1), white)
	s.block(base.translated(Vector3.UP * 1.72), Vector3(7.9, 1.18, 15.5), white)
	s.block(base.translated(Vector3.UP * 2.9), Vector3(7.88, 1.31, 15.46), glass)
	s.block(base.translated(Vector3.UP * 4.21), Vector3(8.4, 0.35, 16.6), orange)
	s.block(base.translated(Vector3.UP * 4.56), Vector3(5.2, 0.67, 6.1), white)
	s.block(base.translated(Vector3.UP * 5.23), Vector3(5.5, 1.13, 6.28), glass)
	s.block(base.translated(Vector3.UP * 6.36), Vector3(6.2, 0.31, 7.3), white)
	for sign_z in [-1, 1]:
		s.block(base.translated(Vector3(0, 1.72, sign_z * 10.55)), Vector3(7, 0.26, 3.2), Color("bcb49d"))
		s.block(base.translated(Vector3(0, 4.56, sign_z * 5.3)), Vector3(2.2, 1.31, 1.47), blue)
		s.block(base.translated(Vector3(sign_z * 4.72, 1.72, 0)), Vector3(0.19, 0.69, 21.5), white)
		if not simple:
			for i in 7:
				s.block(base.translated(Vector3(sign_z * 3.94, 2.9, 2.1 * (i - 3))), Vector3(0.12, 1.31, 0.19), white)
	return s.mesh()
