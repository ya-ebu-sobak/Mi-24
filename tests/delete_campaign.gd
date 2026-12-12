extends SceneTree

# Только во временном профиле. Проверяем и отказ, и подтверждение удаления.
func _initialize() -> void:
	call_deferred("_check")

func _check() -> void:
	var profile := OS.get_environment("MI24_TEST_DIR")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/") or DirAccess.dir_exists_absolute("user://campaigns"):
		quit(2)
		return
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game._on_campaign_created(0, 0, 0)
	var other := "user://logs/test_other.log"
	assert(not FileAccess.file_exists(other))
	var f := FileAccess.open(other, FileAccess.WRITE)
	assert(f != null)
	f.close()
	var menu = game.menu
	menu._show("camp")
	menu._del_btn.pressed.emit()
	assert(game.campaign != null and menu._save_btn.visible)
	menu.show_main()
	menu._show("camp")
	menu._del_btn.pressed.emit()
	assert(game.Campaign.list_saves().size() == 1)
	menu._del_btn.pressed.emit()
	assert(game.campaign == null and not menu._save_btn.visible)
	menu.save_requested.emit()
	assert(game.Campaign.list_saves().is_empty())
	assert(FileAccess.file_exists(other))
	print("DELETE_OK")
	quit()
