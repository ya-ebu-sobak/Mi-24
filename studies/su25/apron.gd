extends RefCounted

# Общий свет для всех трёх ракурсов. Дальний план даёт ориентир за стеклом.
static func build(parent: Node3D) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	var sky := ProceduralSkyMaterial.new()
	sky.sky_top_color = Color("53789c")
	sky.sky_horizon_color = Color("dee6e8")
	sky.ground_horizon_color = sky.sky_horizon_color
	sky.ground_bottom_color = Color("73716d")
	sky.sun_angle_max = 0.2
	env.sky.sky_material = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.73
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 42.0
	env.fog_depth_end = 250.0
	env.fog_light_color = Color("d1d9de")
	env.fog_density = 0.95
	parent.get_world_3d().environment = env
	var sun := DirectionalLight3D.new()
	parent.add_child(sun)
	sun.rotation_degrees = Vector3(-42, -132, 0)
	sun.light_color = Color("fff0d6")
	sun.light_energy = 0.95
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 52.0
	sun.shadow_bias = 0.025
	var fill := OmniLight3D.new()
	parent.add_child(fill)
	fill.position = Vector3(0, 2.46, -3.52)
	fill.light_color = Color("fcf4e7")
	fill.light_energy = 0.28
	fill.light_specular = 0.14
	fill.omni_range = 1.45
	var ground := MeshInstance3D.new()
	var concrete := PlaneMesh.new()
	concrete.size = Vector2(1800, 1800)
	var material := ShaderMaterial.new()
	material.shader = preload("res://apron.gdshader")
	ground.mesh = concrete
	ground.material_override = material
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(ground)
