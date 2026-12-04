extends Control
# Главное меню (стартовый экран): случайная битва, кампания (новая/продолжить/запись итога),
# настройки управления, выход. Сборка кодом в стиле hud.gd; игровую логику не содержит —
# выбор режима уходит сигналом в main.gd (точка сборки). Заменяет прежние две кнопки
# «Аркадный/Хардкор»: хардкор теперь флажок рядом с режимом.

signal mode_selected(mode: int, hard: bool, save: String)
signal save_requested()

enum Mode { BATTLE, CAMPAIGN_NEW, CAMPAIGN_LOAD }

const Bindings = preload("res://bindings.gd")
const Campaign = preload("res://campaign.gd")

var bindings                    # bindings.gd, выставляет main
var campaign_active := false    # хост ведёт кампанию — показать кнопку записи итога
var _hard: CheckBox
var _pages := {}
var _bind_btns := {}
var _save_list: VBoxContainer
var _save_btn: Button
var _status: Label

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.06, 0.045, 0.92)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	panel.add_child(root)
	root.add_child(_build_main())
	root.add_child(_build_campaign())
	root.add_child(_build_controls())
	_show("main")

func _build_main() -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_pages["main"] = v
	var t := lbl("МИ-35М", 34)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var s := lbl("Выбери режим полёта", 16)
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(s)
	_hard = CheckBox.new()
	_hard.text = "Хардкор (сильная инерция, реалистичный полёт)"
	v.add_child(_hard)
	v.add_child(btn("Случайная битва", func(): _select(Mode.BATTLE, "")))
	v.add_child(btn("Кампания…", func(): _show("camp")))
	v.add_child(btn("Настройки управления…", func(): _show("ctr")))
	v.add_child(btn("Выход", func(): get_tree().quit()))
	var hint := lbl("Случайная битва — полигон с несколькими своими и вражескими полками.\nВ коопе мир задаёт хост: клиент выбирает любой режим, подключается через F1\nи получает полки/кампанию от хоста.", 13)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(hint)
	return v

func _build_campaign() -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_pages["camp"] = v
	v.add_child(lbl("Кампания", 26))
	v.add_child(btn("Новая кампания", func(): _select(Mode.CAMPAIGN_NEW, "")))
	v.add_child(lbl("Продолжить:", 16))
	_save_list = VBoxContainer.new()
	_save_list.add_theme_constant_override("separation", 4)
	v.add_child(_save_list)
	_save_btn = btn("Записать итог вылета и сохранить", func(): save_requested.emit())
	_save_btn.visible = campaign_active
	v.add_child(_save_btn)
	_status = lbl("", 13)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(460, 0)
	v.add_child(_status)
	v.add_child(btn("Назад", func(): _show("main")))
	return v

func _build_controls() -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	_pages["ctr"] = v
	v.add_child(lbl("Настройки управления", 26))
	for a in Bindings.ACTIONS:
		var h := HBoxContainer.new()
		var l := lbl(Bindings.TITLES[a], 14)
		l.custom_minimum_size.x = 250
		h.add_child(l)
		var b := Button.new()
		b.custom_minimum_size.x = 180
		b.pressed.connect(_begin_bind.bind(a))
		h.add_child(b)
		_bind_btns[a] = b
		v.add_child(h)
	var hint := lbl("Нажми «Назначить» и нажми новую клавишу. Esc — отмена.\nМышь (ЛКМ) и джойстик настраиваются в меню F1.", 13)
	v.add_child(hint)
	v.add_child(btn("Сбросить по умолчанию", func(): bindings.reset_defaults()))
	v.add_child(btn("Назад", _controls_back))
	return v

func _begin_bind(a: String) -> void:
	if bindings != null:
		bindings.begin_bind(a)

func _controls_back() -> void:
	if bindings != null:
		bindings.cancel_bind()
	_show("main")

func _show(which: String) -> void:
	for k in _pages:
		_pages[k].visible = k == which
	if which == "camp":
		_save_btn.visible = campaign_active
		_refresh_saves()

func _refresh_saves() -> void:
	for c in _save_list.get_children():
		_save_list.remove_child(c)
		c.free()
	for sname in Campaign.list_saves():
		_save_list.add_child(btn(sname.replace("campaign_", "Кампания "), _load_save.bind(sname)))
	if _save_list.get_child_count() == 0:
		_save_list.add_child(lbl("Пока нет сохранений.", 13))

func _load_save(sname: String) -> void:
	_select(Mode.CAMPAIGN_LOAD, sname)

func _select(mode: int, save: String) -> void:
	mode_selected.emit(mode, _hard.button_pressed, save)

func set_status(t: String) -> void:
	_status.text = t

func lbl(t: String, s: int) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", s)
	return l

func btn(t: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(320, 40)
	b.pressed.connect(cb)
	return b

func _process(_d: float) -> void:
	if not visible:
		return
	if _pages["ctr"].visible and bindings != null:
		for a in Bindings.ACTIONS:
			var b: Button = _bind_btns[a]
			b.text = "Нажмите клавишу…" if bindings.binding == a else "Назначить (%s)" % bindings.label(a)
