extends SceneTree

# Повторные выходы в меню. Для длительного прогона увеличьте число после --.
# godot --headless -s tests/session.gd -- 20
func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var cycles := 20 if args.is_empty() else int(args[0])
	if cycles < 1:
		quit(2)
		return
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	var first := 0
	for i in cycles:
		var old := _references(game)
		game._on_mode_selected(game.menu.Mode.BATTLE, false, "")
		if not game.started or not game.view.snd.playing or old.is_empty():
			quit(1)
			return
		await create_timer(0.25).timeout
		game.to_menu()
		# Даём движку завершить звук и освободить удалённые узлы.
		await create_timer(0.5).timeout
		if game.started or game.view.snd.playing or not game.menu.visible:
			quit(1)
			return
		for ref in old:
			if ref.get_ref() != null:
				push_error("После смены мира остались старые объекты")
				quit(1)
				return
		var memory := OS.get_static_memory_usage()
		if i == 0:
			first = memory
		print("Цикл %d, старых объектов 0 из %d, память движка %d КиБ, изменение %+d КиБ" % [
			i + 1, old.size(), memory / 1024, (memory - first) / 1024])
	print("SESSION_OK")
	quit()

func _references(game) -> Array:
	var old := []
	for regiment in game.sim.targets.regiments:
		old.append(weakref(regiment))
		for unit in regiment.units:
			old.append(weakref(unit))
	return old
