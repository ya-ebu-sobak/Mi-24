extends MeshInstance3D

# Ноль — на дороге между осями. Вперёд вдоль −Z, вверх вдоль +Y.
enum Kind { SHUTTLE, PARCEL, SERVICE }
const WHEELBASE := [4.00, 3.30, 3.72]
const TRACK := [1.769, 1.621, 1.747]
const RADIUS := [0.388, 0.350, 0.418]
const PAINT := preload("res://courier/paint.gdshader")

# Один парк на просмотр. Строим только те сетки, которые попали в кадр.
class Fleet:
	const Coachwork := preload("res://courier/coachwork.gd")
	const CONTACT := preload("res://courier/contact.gdshader")
	var _meshes := {}
	var _shades := {}
	var _plain: StandardMaterial3D

	func shape(kind: int, detailed: bool) -> ArrayMesh:
		var key := 2 * kind + int(detailed)
		if not _meshes.has(key):
			var body := Coachwork.new().make(kind, WHEELBASE[kind], RADIUS[kind], detailed)
			if not detailed:
				if not _plain:
					_plain = StandardMaterial3D.new()
					_plain.vertex_color_use_as_albedo = true
					_plain.vertex_color_is_srgb = true
					_plain.roughness = 0.72
				body.surface_set_material(0, _plain)
			_meshes[key] = body
		return _meshes[key]

	func shade(kind: int) -> PlaneMesh:
		if not _shades.has(kind):
			var body := shape(kind, true).get_aabb()
			var plane := PlaneMesh.new()
			plane.size = Vector2(body.size.x + 2.79, body.size.z + 2.79)
			plane.center_offset.y = 0.043
			var ink := ShaderMaterial.new()
			ink.shader = CONTACT
			ink.set_shader_parameter("span", Vector3(body.size.x * 0.5 - 0.20, body.size.z * 0.5 - 0.17, WHEELBASE[kind] * 0.5))
			plane.material = ink
			_shades[kind] = plane
		return _shades[kind]

var _fleet: Fleet
var _kind := -1
var _paint: ShaderMaterial
var _shade: MeshInstance3D
var _near := false

func configure(fleet: Fleet, kind: int) -> void:
	_fleet = fleet
	_kind = clampi(kind, 0, Kind.SERVICE)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh = null
	if _shade:
		_shade.hide()

# Угол колёс вычисляется от пройденного пути. Пауза и перемотка не требуют истории.
func display(pose: Transform3D, distance: float, detailed := true) -> void:
	transform = pose
	if not mesh or detailed != _near:
		_near = detailed
		mesh = _fleet.shape(_kind, detailed)
		if detailed:
			if not _paint:
				_paint = ShaderMaterial.new()
				_paint.shader = PAINT
				_shade = MeshInstance3D.new()
				_shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(_shade)
			_shade.mesh = _fleet.shade(_kind)
		if _shade:
			_shade.visible = detailed
		material_override = _paint if detailed else null
	if detailed:
		_paint.set_shader_parameter("turn", fposmod(distance / RADIUS[_kind], TAU))
