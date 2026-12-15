extends RefCounted

const Terrain = preload("res://terrain.gd")

static func material(heights: PackedFloat32Array, sunlight: Vector3, grain: Texture2D) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	if grain:
		# Копируем рассчитанную сетку высот один раз. Уровень воды и рельеф прежние.
		var width := Terrain.GRID_N + 1
		var image := Image.create_from_data(width, width, false, Image.FORMAT_RF, heights.to_byte_array())
		mat.shader = preload("res://water.gdshader")
		mat.set_shader_parameter("grain", grain)
		mat.set_shader_parameter("heights", ImageTexture.create_from_image(image))
		mat.set_shader_parameter("world_size", Terrain.SIZE)
		mat.render_priority = -2
	else:
		# Без ряби не нужны текстуры и копирование экрана.
		mat.shader = preload("res://water_simple.gdshader")
	mat.set_shader_parameter("sunlight", sunlight.normalized())
	mat.set_shader_parameter("compat", RenderingServer.get_current_rendering_method() == "gl_compatibility")
	return mat
