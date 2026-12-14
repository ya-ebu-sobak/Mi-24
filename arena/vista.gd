extends Node3D

# Окружение принадлежит только отдельному окну арены.
const Shore = preload("res://arena/shore.gd")
const SUN := Vector3(-0.490, 0.291, -0.821)
var _grain: ImageTexture
var _simple := false
var _shore: Shore

func setup(low: bool) -> void:
	_simple = low
	_grain = _texture()
	var sky := Sky.new()
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	sky.sky_material = _paint(preload("res://arena/sky.gdshader"))
	var environment := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("b9d3e9")
	env.ambient_light_energy = 0.78
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	environment.environment = env
	add_child(environment)
	var light := DirectionalLight3D.new()
	light.light_color = Color("ffd29b")
	light.light_energy = 1.68
	light.basis = Basis.looking_at(-SUN)
	add_child(light)
	var basin := preload("res://arena/basin.gd").new()
	basin.build(low)
	var land := basin.slopes()
	var trees := basin.pines()
	var stone := _paint(preload("res://arena/stone.gdshader"))
	var finish := _paint(preload("res://arena/village.gdshader"))
	_shore = Shore.new()
	add_child(_shore)
	_shore.setup(low, finish, _paint(preload("res://arena/wake.gdshader")), basin, SUN)
	var shade := basin.shade()
	stone.set_shader_parameter("tree_shade", shade)
	finish.set_shader_parameter("tree_shade", shade)
	var needles := _paint(preload("res://arena/pines.gdshader"))
	for flip in [1.0, -1.0]:
		var hills := _shape(land, stone)
		hills.scale.y = flip
		var forest := MultiMeshInstance3D.new()
		forest.multimesh = trees
		forest.material_override = needles
		forest.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		forest.scale.y = flip
		add_child(forest)
	var water := PlaneMesh.new()
	water.size = Vector2(34000.0, 34000.0)
	var surface := preload("res://arena/calm.gdshader") if low else preload("res://arena/water.gdshader")
	var lake := _paint(surface)
	lake.render_priority = -2
	_shape(water, lake)
	_shape(basin.shelves(), _paint(preload("res://arena/shelf.gdshader")))

func at(seconds: float) -> void:
	_shore.at(seconds)

func _shape(mesh: Mesh, material: Material) -> MeshInstance3D:
	var body := MeshInstance3D.new()
	body.mesh = mesh
	body.material_override = material
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(body)
	return body

func _paint(shader: Shader) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("compat", RenderingServer.get_current_rendering_method() == "gl_compatibility")
	material.set_shader_parameter("simple", _simple)
	material.set_shader_parameter("sunlight", SUN.normalized())
	material.set_shader_parameter("grain", _grain)
	return material

func _texture() -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = 71113
	var data := PackedByteArray()
	data.resize(128 * 128 * 4)
	for i in 128 * 128:
		data.encode_u32(i * 4, rng.randi())
	var image := Image.create_from_data(128, 128, false, Image.FORMAT_RGBA8, data)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
