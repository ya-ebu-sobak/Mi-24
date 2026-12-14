extends RefCounted

# Материал существует только вблизи. При смене вида или сравнении
# восстанавливаем исходное назначение, не меняя ресурс модели.
var _part: MeshInstance3D
var _indices: Array[int] = []
var _finish: ShaderMaterial
var _enabled := false

func prepare(model: Node3D, tandem: bool) -> void:
	_part = model.find_child("fuselage", true, false) if tandem else model.get_node("vehicle#cockpit_58")
	if not _part:
		return
	var src := _part.mesh.surface_get_material(0) as StandardMaterial3D
	if not src or not src.albedo_texture or not src.normal_texture or not src.metallic_texture:
		return
	_finish = ShaderMaterial.new()
	# У варианта для крупного плана остаётся имя того же материала в OBJ или GLB.
	_finish.resource_name = src.resource_name
	_finish.shader = (preload("res://showroom/enamel30.gdshader") if tandem
			else preload("res://showroom/enamel25.gdshader"))
	_finish.set_shader_parameter("dye", src.albedo_texture)
	_finish.set_shader_parameter("mesh_normal", src.normal_texture)
	_finish.set_shader_parameter("surface", src.metallic_texture)
	_finish.set_shader_parameter("relief", src.normal_scale)
	for i in _part.mesh.get_surface_count():
		if _part.mesh.surface_get_material(i) == src and not _part.get_surface_override_material(i):
			_indices.append(i)

func show_detail(enabled: bool) -> void:
	if _enabled == enabled:
		return
	_enabled = enabled
	for i in _indices:
		_part.set_surface_override_material(i, _finish if enabled else null)
