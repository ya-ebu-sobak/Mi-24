extends SceneTree

# Снимки с номерами участков. Запускать из редакторской версии Godot с исходниками.
const Room = preload("res://showroom/showroom.gd")
const Aircraft = preload("res://aircraft.gd")
const Regions = preload("res://tools/gallery/regions.gd")
const VIEWS := {"S25": 2, "S30-F": 6, "S30-R": 7}
var room := Room.new()
var sheet := Control.new()
var seat := ""
var targets := {}
var out := ""
var selected := ""

func _initialize() -> void:
	call_deferred("_go")

func _go() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		selected = args[0]
		if args.size() != 1 or not Regions.PARTS.has(selected):
			push_error("Укажите один номер из реестра, например S25-14")
			quit(1)
			return
	out = OS.get_environment("SNAP")
	if out.is_empty():
		out = "user://regions"
	Engine.max_fps = 90
	root.add_child(room)
	root.add_child(sheet)
	sheet.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sheet.draw.connect(_labels)
	for model in [1, 2]:
		if not selected.is_empty() and selected.begins_with("S25") != (model == 1):
			continue
		room.open(Aircraft.info(model).models[0])
		var start := Time.get_ticks_msec()
		while not room.viewer:
			await process_frame
			if (room._pending.is_empty() and not room.viewer) or Time.get_ticks_msec() - start > 45000:
				push_error("Для карты нужны обе исходные модели в assets")
				quit(1)
				return
		room.ui.hide()
		for name in (["S25"] if model == 1 else ["S30-F", "S30-R"]):
			if not selected.is_empty() and not selected.begins_with(name):
				continue
			seat = name
			room.viewer.select_view(VIEWS[seat])
			room.stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			for i in 5:
				await RenderingServer.frame_post_draw
			_project()
			sheet.queue_redraw()
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			var file := "%s-%s.jpg" % [out, seat if selected.is_empty() else selected]
			if root.get_texture().get_image().save_jpg(file, 0.96) != OK:
				push_error(file)
				quit(1)
				return
			print(ProjectSettings.globalize_path(file))
		room.close()
		for i in 4:
			await process_frame
	print("GUIDE_OK")
	quit()

func _project() -> void:
	var relief := room.viewer.get_node("Aircraft/Relief") as Node3D
	var camera := room.stage.get_camera_3d()
	targets.clear()
	var order := range(1, 14) if selected.is_empty() else [int(selected.right(2))]
	for j in order:
		var row: Array = Regions.PARTS["%s-%02d" % [seat, j]]
		var mid := Vector3(row[Regions.LO] + row[Regions.HI]) * 0.0000005
		var uv := camera.unproject_position(relief.to_global(mid)) / Vector2(room.stage.size)
		targets[j] = (uv * sheet.size).round()

func _labels() -> void:
	var font := ThemeDB.fallback_font
	var sea := Color("112331")
	var gold := Color("ffd388")
	var pos := Vector2(26, 26)
	sheet.draw_rect(Rect2(pos, Vector2(286, 50)), sea)
	sheet.draw_rect(Rect2(pos, Vector2(4, 50)), gold)
	var title := seat + "    /    Стёкла  01–13" if selected.is_empty() else selected
	sheet.draw_string(font, pos + Vector2(18, 32), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 21, gold)
	for n in targets:
		var p: Vector2 = targets[n]
		if not selected.is_empty():
			var label := (p + Vector2(42, -42)).clamp(Vector2(18, 18), sheet.size - Vector2(18, 18))
			sheet.draw_line(p, label, sea, 4.0, true)
			sheet.draw_line(p, label, gold, 2.0, true)
			sheet.draw_circle(p, 3, gold, true, -1, true)
			p = label
		sheet.draw_circle(p, 16, gold, true, -1, true)
		sheet.draw_circle(p, 14, sea, true, -1, true)
		sheet.draw_string(font, p + Vector2(-14, 6), "%02d" % n, HORIZONTAL_ALIGNMENT_CENTER, 28, 15, Color.WHITE)
