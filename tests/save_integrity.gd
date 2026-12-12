extends SceneTree

# Запускать только с отдельным профилем. Пример для Linux:
# tmp=$(mktemp -d) && XDG_DATA_HOME="$tmp" MI24_TEST_DIR="$tmp" godot --headless --quit-after 10 -s tests/save_integrity.gd
const Campaign = preload("res://campaign.gd")

func _initialize() -> void:
	var profile := OS.get_environment("MI24_TEST_DIR")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/") or not Campaign.list_saves().is_empty():
		quit(2)
		return
	var c := Campaign.new()
	c.new_campaign(123)
	var slot := c.save_name()
	var path := Campaign.SAVE_DIR + "/" + slot + ".json"
	assert(c.save())
	var stamp := int(c.state.created)
	assert(Campaign._free_timestamp(123, stamp) == stamp + 1)
	assert(Campaign._free_timestamp(124, stamp) == stamp)
	var first := FileAccess.get_file_as_string(path)
	c.state.sorties = 2
	assert(c.save())
	var second := FileAccess.get_file_as_string(path)
	assert(DirAccess.make_dir_absolute(path + ".tmp") == OK)
	assert(not c.save())
	assert(FileAccess.get_file_as_string(path) == second)
	assert(DirAccess.remove_absolute(path + ".tmp") == OK)
	var future := JSON.stringify({"version": Campaign.VERSION + 1})
	_write(path, future)
	assert(not c.load_save(slot))
	assert(c.state.get("sorties") == 2)
	assert(not c.save())
	assert(FileAccess.get_file_as_string(path) == future)
	assert(FileAccess.get_file_as_string(path + ".bak") == first)
	_write(path, "{")
	assert(c.load_save(slot) and c.state.sorties == 0)
	assert(c.save())
	assert(FileAccess.get_file_as_string(path + ".bak") == first)
	c.state.sorties = 3
	assert(c.save())
	assert(c.load_save(slot) and c.state.sorties == 3)
	assert(DirAccess.remove_absolute(path) == OK)
	_write(path + ".tmp", second.left(10))
	assert(Campaign.list_saves() == [slot])
	assert(c.load_save(slot) and c.state.sorties == 0)
	assert(Campaign.delete_all_saves() == 1)
	assert(DirAccess.open(Campaign.SAVE_DIR).get_files().is_empty())
	var legacy: Dictionary = JSON.parse_string(first)
	legacy.version = 5
	legacy.erase("war_clock")
	_write(path, JSON.stringify(legacy))
	assert(c.load_save(slot) and c.state.version == Campaign.VERSION and c.state.war_clock == 0.0)
	print("SAVE_OK")
	quit()

func _write(path: String, data: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	assert(f.store_string(data))
	f.close()
