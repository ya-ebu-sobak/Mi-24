extends SceneTree

# Сравниваем одинаковые группы из 32 машин в одном кадре без теней и интерфейса.
func _initialize() -> void:
	call_deferred("_measure")

func _measure() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("Для замера нужен запуск с графикой")
		quit(2)
		return
	var view := preload("res://viewer.tscn").instantiate()
	root.add_child(view)
	view.set_process_unhandled_input(false)
	for node in ["Overlay", "Near", "Far"]:
		view.get_node(node).hide()
	view.get_node("Sun").shadow_enabled = false
	var camera := view.get_node("Camera") as Camera3D
	camera.position = Vector3(19, 28, -48)
	camera.look_at(Vector3.ZERO)
	camera.fov = 54
	var groups: Array[Node3D] = []
	for path in ["res://near.glb", "res://far.glb"]:
		var group := Node3D.new()
		root.add_child(group)
		group.hide()
		var model := load(path) as PackedScene
		for x in 8:
			for z in 4:
				var truck := model.instantiate() as Node3D
				truck.position = Vector3((x - 3.5) * 4.3, 0, (z - 1.5) * 9)
				group.add_child(truck)
		groups.append(group)
	print(RenderingServer.get_video_adapter_name(), " ", root.size)
	var frames := [[], []]
	# Чередуем модели, исключаем прогрев после переключения.
	for i in [0, 1, 1, 0, 0, 1]:
		groups[i].show()
		for j in 8:
			await RenderingServer.frame_post_draw
		var last := Time.get_ticks_usec()
		for j in 25:
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			frames[i].append(now - last)
			last = now
		print("Модель %d, вызовов %d, примитивов %d" % [i,
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
		groups[i].hide()
	for i in 2:
		frames[i].sort()
		print("%s, медиана %.2f мс, p95 %.2f мс" % ["Дальняя" if i else "Ближняя",
			frames[i][37] / 1000.0, frames[i][71] / 1000.0])
	quit()
