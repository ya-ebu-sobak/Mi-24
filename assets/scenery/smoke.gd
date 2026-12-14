extends RefCounted

# У всех столбов дыма одна сетка и один материал. Время идёт только с миром,
# без таймеров и привязки к абсолютным часам сети.
const Scenery = preload("res://scenery.gd")
const Plume = preload("res://assets/scenery/plume.gd")
const LIMIT := 24
const BURN := 18.0
const LIFETIME := 90.0

class Column extends MeshInstance3D:
	var until := 0.0

var _active: Array[Column] = []
var _seconds := 0.0
var _plume: ArrayMesh
var _material: ShaderMaterial
var _simple: SphereMesh

func _init(detailed: bool = Scenery.enabled("smoke")) -> void:
	if detailed:
		_plume = Plume.new().build(Vector2(0.74, -0.29))
		_material = _plume.surface_get_material(0)
	else:
		_build_simple()

func show_at(parent: Node3D, distance: float) -> void:
	if not parent.is_inside_tree() or parent.is_queued_for_deletion():
		return
	if not _plume:
		_simple_smoke(parent)
		return
	if _active.size() >= LIMIT:
		_retire()
	var column := Column.new()
	column.mesh = _plume
	column.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	column.visibility_range_end = distance
	column.until = _seconds + LIFETIME
	parent.add_child(column)
	# Объём отсечения вытянут вдоль ветра и не должен поворачиваться с родителем.
	column.global_transform = Transform3D(Basis.IDENTITY, parent.global_position)
	column.set_instance_shader_parameter("window", Vector3(_seconds, _seconds + BURN, column.until))
	_active.append(column)

func advance(dt: float) -> void:
	if _active.is_empty() or dt <= 0.0:
		return
	_seconds += dt
	while not _active.is_empty() and (not is_instance_valid(_active[0]) or _active[0].until <= _seconds):
		_retire()
	if _active.is_empty():
		_seconds = 0.0
	_material.set_shader_parameter("seconds", _seconds)

func _retire() -> void:
	var column = _active.pop_front()
	if is_instance_valid(column):
		column.hide()
		column.queue_free()

func clear() -> void:
	while not _active.is_empty():
		_retire()
	_seconds = 0.0
	if _material:
		_material.set_shader_parameter("seconds", 0.0)

# Прежние частицы для простого режима. Текстура шума и шейдер ему не нужны.
func _build_simple() -> void:
	_simple = SphereMesh.new()
	_simple.radius = 0.5
	_simple.height = 1.0
	_simple.radial_segments = 6
	_simple.rings = 3
	var pm := StandardMaterial3D.new()
	pm.vertex_color_use_as_albedo = true
	pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pm.roughness = 1.0
	_simple.material = pm

func _simple_smoke(parent: Node3D) -> void:
	var sm := CPUParticles3D.new()
	sm.one_shot = true
	sm.explosiveness = 0.6
	sm.amount = 24
	sm.lifetime = 3.0
	sm.direction = Vector3.UP
	sm.spread = 20.0
	sm.initial_velocity_min = 2.0
	sm.initial_velocity_max = 4.0
	sm.gravity = Vector3(0, 1.0, 0)
	sm.scale_amount_min = 1.5
	sm.scale_amount_max = 3.0
	sm.color = Color(0.1, 0.1, 0.1, 0.7)
	sm.mesh = _simple
	sm.position = Vector3(0, 2.0, 0)
	sm.local_coords = false
	parent.add_child(sm)
	# остов слегка дымит, пока лежит
	var sm2 := CPUParticles3D.new()
	sm2.amount = 6
	sm2.lifetime = 5.0
	sm2.direction = Vector3.UP
	sm2.spread = 12.0
	sm2.initial_velocity_min = 1.0
	sm2.initial_velocity_max = 2.0
	sm2.gravity = Vector3(0, 0.8, 0)
	sm2.scale_amount_min = 1.5
	sm2.scale_amount_max = 2.5
	sm2.color = Color(0.15, 0.15, 0.15, 0.35)
	sm2.mesh = _simple
	sm2.position = Vector3(0, 2.0, 0)
	sm2.local_coords = false
	parent.add_child(sm2)
	sm.emitting = true
	parent.get_tree().create_timer(4.0).timeout.connect(sm.queue_free)
