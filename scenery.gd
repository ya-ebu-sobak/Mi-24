extends RefCounted

# Настройки читаются при построении мира. Ключи запуска не меняют профиль.
const PATH := "user://graphics.cfg"
const OPTIONS := {
	"clouds": ["Облака", "--no-clouds"],
	"water": ["Рябь на воде", "--simple-water"],
	"panel": ["Новая отделка кабины", "--original-panel"],
}

static func saved(cfg: ConfigFile, key: String) -> bool:
	var value = cfg.get_value("scenery", key, true)
	return value if value is bool else true

static func enabled(key: String) -> bool:
	return not OS.get_cmdline_user_args().has(OPTIONS[key][1]) and preference(key)

static func preference(key: String) -> bool:
	var cfg := ConfigFile.new()
	return cfg.load(PATH) != OK or saved(cfg, key)
