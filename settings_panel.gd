extends PanelContainer

# Заголовок и «Закрыть» остаются над прокруткой. В узком окне текст
# настроек не смешивается с приборами, слева по-прежнему видно игру.
var body := VBoxContainer.new()
var scroll := ScrollContainer.new()
var close := Button.new()

func _ready() -> void:
	theme = preload("res://menu_navigation.gd").new().theme()
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color("131e21")
	panel.set_content_margin_all(12)
	panel.set_corner_radius_all(6)
	add_theme_stylebox_override("panel", panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 8)
	add_child(stack)
	var bar := HBoxContainer.new()
	stack.add_child(bar)
	var title := Label.new()
	title.text = "Настройка джойстика"
	title.add_theme_font_size_override("font_size", 22)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	bar.add_child(title)
	close.text = "Закрыть (F1)"
	close.custom_minimum_size.x = 128
	bar.add_child(close)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	stack.add_child(scroll)
	body.add_theme_constant_override("separation", 5)
	body.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(body)
	body.minimum_size_changed.connect(_fit)
	get_viewport().size_changed.connect(_fit)
	visibility_changed.connect(_fit)

func _fit() -> void:
	if not is_visible_in_tree():
		return
	var header := get_combined_minimum_size().y - scroll.get_combined_minimum_size().y
	var available := maxf(get_viewport_rect().size.y - 32.0 - header, 160)
	scroll.custom_minimum_size.y = minf(body.get_combined_minimum_size().y, available)
