extends RefCounted

# Небо и видимый горизонт. Дымка окрашивает объекты, но не перекрывает
# рисунок облаков. Солнце, вода и гребни используют одно направление света.
const Scenery = preload("res://scenery.gd")
const Foothills = preload("res://assets/scenery/foothills.gd")

static func install(world: Node3D, texture: ImageTexture, foothills := true) -> Vector3:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-21, -30, 0)
	sun.light_color = Color("ffe0ad")
	sun.light_energy = 1.68
	world.add_child(sun)
	var sunlight := sun.basis.z
	var simple := not Scenery.enabled("ground")
	var sky := Sky.new()
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	var air := _paint(preload("res://arena/sky.gdshader"), texture, sunlight, simple)
	air.set_shader_parameter("clear_sky", not Scenery.enabled("clouds"))
	sky.sky_material = air
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("b9d3e9")
	env.ambient_light_energy = 0.78
	env.fog_enabled = true
	env.fog_light_color = Color("9ec8d5")
	env.fog_density = 0.000064
	env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	if not foothills:
		return sunlight
	var hills := MeshInstance3D.new()
	hills.name = "Foothills"
	hills.mesh = Foothills.new().build(simple)
	hills.material_override = _paint(preload("res://assets/scenery/foothills.gdshader"), texture, sunlight, simple)
	hills.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(hills)
	return sunlight

static func _paint(shader: Shader, texture: ImageTexture, sunlight: Vector3, simple: bool) -> ShaderMaterial:
	var paint := ShaderMaterial.new()
	paint.shader = shader
	paint.set_shader_parameter("grain", texture)
	paint.set_shader_parameter("compat", RenderingServer.get_current_rendering_method() == "gl_compatibility")
	paint.set_shader_parameter("sunlight", sunlight)
	paint.set_shader_parameter("simple", simple)
	return paint

static func grain() -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = 71113
	var data := PackedByteArray()
	data.resize(128 * 128 * 4)
	for i in 128 * 128:
		data.encode_u32(i * 4, rng.randi())
	var image := Image.create_from_data(128, 128, false, Image.FORMAT_RGBA8, data)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
