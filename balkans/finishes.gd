extends RefCounted

# Небо принадлежит только камере обзора. Освещение, дымка и блики
# используют одно направление солнца в обоих шейдерах.
const Scenery = preload("res://scenery.gd")
const Stream = preload("res://balkans/stream.gd")

static func apply(camera: Camera3D, stream: Stream, low_quality := false) -> void:
	var noise := _noise()
	var ground := ShaderMaterial.new()
	var clouds := ShaderMaterial.new()
	ground.shader = load("res://balkans/land.gdshader")
	clouds.shader = load("res://balkans/day.gdshader")
	var clear := not Scenery.enabled("clouds")
	for material in [ground, clouds]:
		material.set_shader_parameter("grain", noise)
		material.set_shader_parameter("sunlight", Vector3(-0.751, 0.345, 0.563).normalized())
		material.set_shader_parameter("simple", low_quality)
		material.set_shader_parameter("compat", RenderingServer.get_current_rendering_method() == "gl_compatibility")
	clouds.set_shader_parameter("clear_sky", clear)
	# На слабых ПК не вычисляем отражение облаков в каждом пикселе моря.
	ground.set_shader_parameter("clear_sky", clear or low_quality)
	ground.set_shader_parameter("terrain_detail", not low_quality and Scenery.enabled("ground"))
	ground.set_shader_parameter("ripples", Scenery.enabled("water"))
	stream.terrain_material = ground
	# Морское дно и берег входят в тот же меш, координаты волн привязаны к суше.
	stream.include_water = false
	stream.use_palette = false
	var sky := Sky.new()
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	sky.sky_material = clouds
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	camera.environment = env

# Таблица случайных чисел с повторами. Вместе с уровнями детализации — 86 КБ.
static func _noise() -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4179
	var data := PackedByteArray()
	data.resize(128 * 128 * 4)
	for i in 128 * 128:
		data.encode_u32(i * 4, rng.randi())
	var image := Image.create_from_data(128, 128, false, Image.FORMAT_RGBA8, data)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
