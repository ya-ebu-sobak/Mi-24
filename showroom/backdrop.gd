extends RefCounted

# За перроном — два общих меша, без нового света и теней на модели.
# Исходная панорама по-прежнему освещает кабину и даёт отражения.
const Daylight = preload("res://assets/scenery/daylight.gd")
const Foothills = preload("res://assets/scenery/foothills.gd")

static func build(parent: Node3D, sunlight: Vector3, floor_y: float) -> void:
	var grain := Daylight.grain()
	var hills := MeshInstance3D.new()
	hills.name = "Ridgeline"
	hills.mesh = Foothills.new().build(true)
	hills.scale = Vector3(0.046, 0.031, 0.046)
	_add(parent, hills, preload("res://assets/scenery/foothills.gdshader"), sunlight, grain, floor_y)
	var pines := MultiMeshInstance3D.new()
	pines.name = "Groves"
	pines.multimesh = _groves()
	_add(parent, pines, preload("res://arena/pines.gdshader"), sunlight, grain, floor_y)

static func _add(parent: Node3D, mesh: GeometryInstance3D, shader: Shader, sunlight: Vector3, grain: Texture2D, floor_y: float) -> void:
	var paint := ShaderMaterial.new()
	paint.shader = shader
	paint.set_shader_parameter("grain", grain)
	paint.set_shader_parameter("sunlight", sunlight)
	paint.set_shader_parameter("simple", true)
	paint.set_shader_parameter("compat", RenderingServer.get_current_rendering_method() == "gl_compatibility")
	mesh.material_override = paint
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mesh.position.y = floor_y
	parent.add_child(mesh)

static func _groves() -> MultiMesh:
	var forest := MultiMesh.new()
	forest.transform_format = MultiMesh.TRANSFORM_3D
	forest.use_colors = true
	forest.mesh = QuadMesh.new()
	forest.instance_count = 36 * 43
	var rng := RandomNumberGenerator.new()
	rng.seed = 74136
	for i in forest.instance_count:
		var group := (i % 36) * TAU / 36.0
		var a := group + rng.randfn(0.0, 0.043)
		var radius := 270.0 + 30.0 * cos(group * 7.0) + rng.randfn(0.0, 13.0)
		var h := rng.randf_range(5.8, 11.8) * (0.951 + 0.206 * sin(group * 11.0))
		var width := h * rng.randf_range(0.39, 0.63)
		var base := Vector3(cos(a) * radius, -0.135 * h, sin(a) * radius)
		var color := Color("36534f").lerp(Color("606e4a"), rng.randf())
		color.a = rng.randf()
		forest.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(width, h, width)), base))
		forest.set_instance_color(i, color)
	return forest
