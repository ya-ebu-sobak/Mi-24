extends SceneTree

const Ctl = preload("res://ctl.gd")

func _initialize() -> void:
	var profile := OS.get_environment("MI24_TEST_DIR")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/") or FileAccess.file_exists(Ctl.PATH):
		quit(2)
		return
	var cfg := ConfigFile.new()
	cfg.set_value("axes", "rol_axis", -2)
	cfg.set_value("axes", "pit_axis", 999)
	cfg.set_value("axes", "yaw_axis", 5)
	cfg.set_value("axes", "col_inv", "false")
	cfg.set_value("opt", "col_abs", [])
	cfg.set_value("opt", "dead", 1.0)
	assert(cfg.save(Ctl.PATH) == OK)
	var ctl := Ctl.new()
	assert(ctl.map.rol.axis == 0 and ctl.map.pit.axis == 1 and ctl.map.yaw.axis == 5)
	assert(ctl.map.col.inv and ctl.col_abs and ctl.dead == Ctl.MAX_DEAD)
	assert(is_equal_approx(ctl.dz(1.0), 1.0))
	cfg.set_value("opt", "dead", NAN)
	assert(cfg.save(Ctl.PATH) == OK)
	ctl.load_cfg()
	assert(is_finite(ctl.dead))
	ctl.dev = 24
	ctl.calibrated_device = 24
	ctl.calibrated = true
	ctl.center[0] = 0.4
	ctl.binding = "pit"
	ctl.kbd_active = true
	ctl._device_changed(24, false)
	assert(ctl.dev == -1 and not ctl.calibrated and not ctl.kbd_active)
	assert(ctl.binding.is_empty() and ctl.center[0] == 0.0)
	print("CONTROLLER_OK")
	quit()
