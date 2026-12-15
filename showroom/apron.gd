extends RefCounted

const Pedestals = preload("res://showroom/pedestals.gd")

# Одинаковое дневное освещение во всех ракурсах, в том числе за стеклом.
static func build(parent: Node3D, panorama: Texture2D, surface: Texture2D, shader: Shader, archive := false) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	var sky := PanoramaSkyMaterial.new()
	sky.panorama = panorama
	env.sky.sky_material = sky
	env.sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.27
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.80
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 52.0
	env.fog_depth_end = 510.0
	env.fog_light_color = Color("adbdc5")
	env.fog_density = 0.32
	env.fog_sky_affect = 0.0
	parent.get_world_3d().environment = env
	var sun := DirectionalLight3D.new()
	parent.add_child(sun)
	sun.rotation_degrees = Vector3(-39, -115, 0)
	sun.light_color = Color("fff1db")
	sun.light_energy = 0.85
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 54.0
	sun.directional_shadow_split_1 = 0.28
	sun.shadow_bias = 0.025
	var fill := OmniLight3D.new()
	parent.get_node("Aircraft").add_child(fill)
	fill.position = Vector3(0.02, 0.43, -3.46) if archive else Vector3(0, 2.41, -3.59)
	fill.light_color = Color("fcfbf6")
	fill.light_energy = 0.48 if archive else 0.26
	fill.light_specular = 0.12
	fill.omni_range = 1.38
	var ground := MeshInstance3D.new()
	var concrete := PlaneMesh.new()
	concrete.size = Vector2(1200, 1200)
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("concrete", surface)
	ground.mesh = concrete
	ground.material_override = material
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if archive:
		ground.position.y = Pedestals.FLOOR
		material.set_shader_parameter("on_display", true)
		Pedestals.build(parent)
	parent.add_child(ground)
	if preload("res://scenery.gd").enabled("ground"):
		material.set_shader_parameter("detailed", true)
		preload("res://showroom/backdrop.gd").build(parent, sun.transform.basis.z, ground.position.y)
