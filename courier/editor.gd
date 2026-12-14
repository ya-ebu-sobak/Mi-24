extends ColorRect

# Черновик живёт отдельно от поездки. «Отмена» оставляет время, маршрут
# и камеру такими, какими они были до открытия схемы.
signal applied(trip)
signal cancelled
const Trip = preload("res://courier/trip.gd")
const Chart = preload("res://courier/chart.gd")
var draft := Trip.new()
var chart := Chart.new()
var vehicle := OptionButton.new()
var origin := OptionButton.new()
var destination := OptionButton.new()
var reverse: Button
var detour: Button
var clear: Button
var accept: Button
var cancel: Button
var _start_next := true
var _hint: Label
var _limit: Label
var _count: Label
var _result: Label
var _window: PanelContainer

func build(view) -> void:
	color = Color("071420ac")
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(center)
	_window = PanelContainer.new()
	center.add_child(_window)
	_window.add_theme_stylebox_override("panel", view._frame(Color("14252ffb"), 24))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 28)
	_window.add_child(row)
	var left := _column(row, 12)
	view._label(left, "Карта дорог", 25, view.WHITE)
	chart.trip = draft
	chart.custom_minimum_size = Vector2(700, 390)
	chart.size_flags_vertical = SIZE_EXPAND_FILL
	left.add_child(chart)
	chart.selected.connect(_select)
	chart.road_pressed.connect(_toggle)
	_hint = view._label(left, "", 16, Chart.ROUTE)
	view._label(left, "Нажмите на дорогу, чтобы закрыть или открыть её.", 15, view.MUTED)
	view._label(left, "Серым пунктиром показаны крутые участки.", 15, view.MUTED)
	var right := _column(row, 12)
	right.custom_minimum_size.x = 328
	_option(view, right, vehicle, "Машина", Trip.MODELS, "")
	_limit = view._label(right, "", 15, view.MUTED)
	right.add_child(HSeparator.new())
	_option(view, right, origin, "Старт", Trip.STOPS, "A    ")
	_option(view, right, destination, "Финиш", Trip.STOPS, "B    ")
	reverse = view._button(right, "Поменять местами", 100, _swap)
	vehicle.item_selected.connect(_choice)
	origin.item_selected.connect(_choice)
	destination.item_selected.connect(_choice)
	right.add_child(HSeparator.new())
	_count = view._label(right, "", 15, view.MUTED)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	right.add_child(actions)
	detour = view._button(actions, "Задать объезд", 160, _block_middle)
	clear = view._button(actions, "Открыть все", 160, _clear)
	_result = view._label(right, "", 17, view.WHITE)
	_result.custom_minimum_size = Vector2(324, 55)
	_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_result.size_flags_vertical = SIZE_EXPAND_FILL
	accept = view._button(right, "Показать в 3D", 100, _apply)
	accept.add_theme_stylebox_override("normal", view._frame(Color("25685f"), 7))
	accept.add_theme_stylebox_override("hover", view._frame(Color("277f72"), 7))
	cancel = view._button(right, "Отмена", 100, cancelled.emit)
	hide()

func _column(row: HBoxContainer, gap: int) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", gap)
	row.add_child(box)
	return box

func _option(view, parent: Control, box: OptionButton, title: String, choices: Array, prefix: String) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var caption: Label = view._label(row, prefix + tr(title), 16, view.WHITE)
	caption.custom_minimum_size.x = 106
	box.add_theme_font_size_override("font_size", 16)
	box.custom_minimum_size.y = 40
	box.size_flags_horizontal = SIZE_EXPAND_FILL
	box.get_popup().max_size.y = 345
	for choice: String in choices:
		box.add_item(tr(choice))
	row.add_child(box)
	box.accessibility_labeled_by_nodes = [box.get_path_to(caption)]

func open(trip: Trip) -> void:
	draft = Trip.new()
	draft.copy_options(trip)
	chart.trip = draft
	_start_next = true
	_refresh()
	show()
	vehicle.grab_focus()

func _swap() -> void:
	var old := draft.start
	draft.start = draft.end
	draft.end = old
	_refresh()

func _choice(_index: int) -> void:
	draft.kind = vehicle.selected
	draft.start = origin.selected
	draft.end = destination.selected
	_refresh()

func _select(index: int) -> void:
	if _start_next:
		draft.start = index
	else:
		draft.end = index
	_start_next = not _start_next
	_refresh()

func _block_middle() -> void:
	var edges := draft.route.edges
	if not edges.is_empty():
		_toggle(edges[edges.size() / 2])

func _toggle(edge: int) -> void:
	draft.toggle(edge)
	_refresh()

func _clear() -> void:
	draft.closed.clear()
	_refresh()

func _refresh() -> void:
	var valid := draft.plan()
	vehicle.select(draft.kind)
	origin.select(draft.start)
	destination.select(draft.end)
	_hint.text = tr("Выберите на карте место старта") if _start_next else tr("Выберите на карте место финиша")
	_limit.text = tr("До %d км/ч  ·  Уклон до %d%%") % [Trip.CRUISE[draft.kind], Trip.GRADE[draft.kind]]
	_count.text = tr("Закрыто дорог  %d") % draft.closed.size()
	clear.disabled = draft.closed.is_empty()
	detour.disabled = not valid
	accept.disabled = not valid
	if valid:
		var sec := ceili(draft.route.duration)
		_result.text = "%s    ·    %02d:%02d" % [draft.distance_text(draft.route.length), sec / 60, sec % 60]
		_result.add_theme_color_override("font_color", Chart.ROUTE)
	else:
		_result.text = tr("Выберите разные остановки.") if draft.start == draft.end else tr("Откройте дорогу или смените машину.")
		_result.add_theme_color_override("font_color", Chart.BLOCKED)
	chart.queue_redraw()

func _apply() -> void:
	if not accept.disabled:
		applied.emit(draft)
