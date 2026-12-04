extends RefCounted
# Назначения клавиш: действие -> keycode. Хранятся в user://controls.cfg (ConfigFile),
# как ctl.gd хранит оси джойстика. Мышь (ЛКМ) и джойстик не трогаем — они свои в roles/ctl.
# Единственный экземпляр живёт в roles.gd; меню настроек управления (menu.gd) только
# читает/пишет. Симуляция Input не знает — как и раньше, клавиши в кнопки превращает roles.

const CFG_PATH := "user://controls.cfg"

# Порядок == порядок строк в меню настроек
const ACTIONS := ["shell", "cannon", "fire"]
const DEFAULTS := {
	"shell": KEY_F,
	"cannon": KEY_G,
	"fire": KEY_SPACE,
}
const TITLES := {
	"shell": "Смена снаряда",
	"cannon": "Пушка",
	"fire": "Огонь (дублёр ЛКМ)",
}

var keys := {}                  # действие -> keycode
var binding := ""               # действие в режиме перепривязки ("" — нет)
var _prev := {}                 # прошлое состояние для just_pressed

func _init() -> void:
	for a in ACTIONS:
		keys[a] = DEFAULTS[a]
	load_cfg()

func load_cfg() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CFG_PATH) != OK:
		return
	for a in ACTIONS:
		var k := int(cfg.get_value("keys", a, DEFAULTS[a]))
		if k > 0:
			keys[a] = k

func save_cfg() -> void:
	var cfg := ConfigFile.new()
	for a in ACTIONS:
		cfg.set_value("keys", a, keys[a])
	cfg.save(CFG_PATH)

func title(a: String) -> String:
	return TITLES.get(a, a)

func label(a: String) -> String:
	return OS.get_keycode_string(int(keys[a]))

func reset_defaults() -> void:
	for a in ACTIONS:
		keys[a] = DEFAULTS[a]
	save_cfg()

func begin_bind(a: String) -> void:
	binding = a

func cancel_bind() -> void:
	binding = ""

# Принять событие клавиши в режиме перепривязки; true — событие поглощено
func feed(e: InputEventKey) -> bool:
	if binding == "" or not e.pressed or e.echo:
		return false
	if e.keycode != KEY_ESCAPE:
		keys[binding] = e.keycode
		save_cfg()
	binding = ""
	return true

func pressed(a: String) -> bool:
	return Input.is_key_pressed(int(keys[a]))

# Фронт нажатия (для циклического переключения снаряда)
func just_pressed(a: String) -> bool:
	var now := Input.is_key_pressed(int(keys[a]))
	var was: bool = _prev.get(a, false)
	_prev[a] = now
	return now and not was
