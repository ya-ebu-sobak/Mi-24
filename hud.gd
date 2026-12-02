extends Control
# Приборы + экран настройки джойстика (F1).

const Ctl = preload("res://ctl.gd")
const AMBER := Color("ffb000")

var ctl
var pitch := 0.0
var roll := 0.0
var speed := 0.0
var alt := 0.0
var vs := 0.0
var hdg := 0.0
var col := 0.0
var crash_msg := ""
var menu_open := false
var show_panel := true
var head_info := ""
var ammo := 0
var ammo_max := 0
var seat := 0                   # 0 — пилот, 1 — стрелок
var gun_ammo := 0
var gun_cap := 0
var gun_yaw := 0.0
var gun_pitch := 0.0
var gun_limited := false
var fov := 80.0
var tgt_alive := 0
var tgt_total := 0
var markers: Array = []
var gun_mark := Vector2.ZERO
var gun_mark_vis := false

# Прицельный комплекс: баллистические марки, захват, упреждение
var rng_valid := false
var rng_dist := -1.0
var rng_id := -1
var ball_vis := false
var ball_pos := Vector2.ZERO
var ball_kind := ""
var tof := 0.0
var lead_vis := false
var lead_pos := Vector2.ZERO
var lock_vis := false
var lock_pos := Vector2.ZERO

# Переменные для прицела
var reticle_pos := Vector2.ZERO
var glass_radius := 100.0
var reticle_visible := false
var reticle_ui: Control
var reticle_shader: ShaderMaterial
var glass_off := Vector2.ZERO     # сдвиг центра стекла (пикс), настройка в F1
var glass_r_scale := 1.0          # множитель радиуса стекла, настройка в F1
var reticle_style := 1            # 0 скрыть, 1 минимальное, 2 полное
var game                          # main.gd — для настроек камеры/стекла
var gun_cam := false               # стрелок сейчас в камере из пушки (зажата ПКМ)
var ret_style_opt: OptionButton

var adi
var menu: PanelContainer
var center: CenterContainer
var menu_scroll: ScrollContainer
var menu_v: VBoxContainer
var dev_btn: Button
var mode_opt: OptionButton
var dz_slider: HSlider
var bind_btns := {}
var inv_boxes := {}
var font: Font

class Adi extends Control:
	var pitch := 0.0
	var roll := 0.0
	func _init() -> void:
		custom_minimum_size = Vector2(120, 120)
		size = Vector2(120, 120)
		clip_contents = true
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _process(_d: float) -> void:
		queue_redraw()
	func _draw() -> void:
		var c := size / 2.0
		var off := pitch * 70.0
		draw_set_transform(c, -roll, Vector2.ONE)
		draw_rect(Rect2(-300, -600 + off, 600, 600), Color("5b86a8"))
		draw_rect(Rect2(-300, off, 600, 600), Color("6b5232"))
		draw_line(Vector2(-300, off), Vector2(300, off), Color.WHITE, 2.0)
		for d in [-20, -10, 10, 20]:
			var y := off - deg_to_rad(float(d)) * 70.0
			draw_line(Vector2(-14, y), Vector2(14, y), Color.WHITE, 2.0)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		draw_polyline(PackedVector2Array([c + Vector2(-35, 0), c + Vector2(-14, 0), c + Vector2(0, 7), c + Vector2(14, 0), c + Vector2(35, 0)]), Color("ffb000"), 3.0)

class Mon extends Control:
	var ctl
	func _init() -> void:
		custom_minimum_size = Vector2(440, 170)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _process(_d: float) -> void:
		queue_redraw()
	func _draw() -> void:
		var f := ThemeDB.fallback_font
		for i in 10:
			var y := i * 17.0
			var v: float = ctl.raw(i)
			draw_string(f, Vector2(0, y + 13), "ось %d" % i, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.8, 0.8, 0.7))
			draw_rect(Rect2(50, y + 2, 200, 12), Color(0.15, 0.18, 0.13))
			draw_rect(Rect2(150, y + 2, 100.0 * v, 12) if v >= 0.0 else Rect2(150.0 + 100.0 * v, y + 2, -100.0 * v, 12), Color("ffb000"))
			draw_line(Vector2(150, y), Vector2(150, y + 16), Color.WHITE, 1.0)
			var tag := ""
			for a in ctl.ORDER:
				if ctl.map[a].axis == i:
					tag += ctl.SHORT[a] + " "
			draw_string(f, Vector2(262, y + 13), "%+.2f  %s" % [v, tag], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.8, 0.9, 0.6))

func _ready() -> void:
	font = ThemeDB.fallback_font
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	adi = Adi.new()
	add_child(adi)
	build_menu()
	_setup_reticle()

func lbl(t: String, s: int) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", s)
	return l

func build_menu() -> void:
	center = CenterContainer.new()
	center.visible = false
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# панель справа, чтобы игру было видно во время настройки
	center.anchor_left = 0.55
	menu = PanelContainer.new()
	center.add_child(menu)
	# панель не влезает в окно целиком — делаем её прокручиваемой, высоту ограничивает _process
	menu_scroll = ScrollContainer.new()
	menu_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	menu.add_child(menu_scroll)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	menu_scroll.add_child(v)
	menu_v = v
	v.add_child(lbl("Настройка джойстика", 22))
	dev_btn = Button.new()
	dev_btn.custom_minimum_size.x = 460
	dev_btn.clip_text = true
	dev_btn.pressed.connect(func(): ctl.next_device())
	v.add_child(dev_btn)
	var mon := Mon.new()
	mon.ctl = ctl
	v.add_child(mon)
	var hint := lbl("Нажми «Назначить» и подвигай нужной осью: она определится сама.", 13)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size.x = 460
	v.add_child(hint)
	for a in Ctl.ORDER:
		var h := HBoxContainer.new()
		var l := lbl(Ctl.NAMES[a], 14)
		l.custom_minimum_size.x = 250
		h.add_child(l)
		var b := Button.new()
		b.custom_minimum_size.x = 160
		b.pressed.connect(ctl.begin_bind.bind(a))
		h.add_child(b)
		bind_btns[a] = b
		var c := CheckBox.new()
		c.text = "инверсия"
		c.toggled.connect(_on_inv.bind(a))
		h.add_child(c)
		inv_boxes[a] = c
		v.add_child(h)
	mode_opt = OptionButton.new()
	mode_opt.add_item("Шаг: абсолютный (рычаг или ползунок газа)")
	mode_opt.add_item("Шаг: скоростной (ручка вверх/вниз меняет шаг)")
	mode_opt.item_selected.connect(_on_mode)
	v.add_child(mode_opt)
	var dh := HBoxContainer.new()
	dh.add_child(lbl("Мёртвая зона", 14))
	dz_slider = HSlider.new()
	dz_slider.min_value = 0.0
	dz_slider.max_value = 0.3
	dz_slider.step = 0.01
	dz_slider.custom_minimum_size.x = 200
	dz_slider.value_changed.connect(_on_dz)
	dh.add_child(dz_slider)
	v.add_child(dh)
	if game != null:
		v.add_child(HSeparator.new())
		v.add_child(lbl("Камера и прицел", 18))
		var seat_names: Array[String] = ["Стрелок: сиденье вбок (м)", "Стрелок: сиденье вверх/вниз (м)", "Стрелок: сиденье вперёд (м)"]
		for i in 3:
			var sv: float = -game.gunner_seat_off.z if i == 2 else game.gunner_seat_off[i]
			add_slider(v, seat_names[i], -2.0, 2.0, 0.01, sv, _on_seat_off.bind(i), "%.2f м")
		var gun_names: Array[String] = ["Стрелок: камера вбок (м)", "Стрелок: камера вверх/вниз (м)", "Стрелок: камера вперёд (м)"]
		for i in 3:
			var gv: float = -game.gunner_eye_off.z if i == 2 else game.gunner_eye_off[i]
			add_slider(v, gun_names[i], -2.0, 2.0, 0.01, gv, _on_gun_off.bind(i), "%.2f м")
		var pilot_names: Array[String] = ["Пилот: камера вбок (м)", "Пилот: камера вверх/вниз (м)", "Пилот: камера вперёд (м)"]
		for i in 3:
			var pv: float = -game.pilot_eye_off.z if i == 2 else game.pilot_eye_off[i]
			add_slider(v, pilot_names[i], -2.0, 2.0, 0.01, pv, _on_pilot_off.bind(i), "%.2f м")
		add_slider(v, "Стекло прицела: радиус ×", 0.4, 2.0, 0.01, glass_r_scale, _on_glass_scale, "×%.2f")
		add_slider(v, "Стекло прицела: сдвиг X (пикс)", -300.0, 300.0, 1.0, glass_off.x, _on_glass_off.bind(0), "%+.0f")
		add_slider(v, "Стекло прицела: сдвиг Y (пикс)", -300.0, 300.0, 1.0, glass_off.y, _on_glass_off.bind(1), "%+.0f")
		var sh := HBoxContainer.new()
		sh.add_child(lbl("Перекрестие", 14))
		ret_style_opt = OptionButton.new()
		ret_style_opt.add_item("Скрыть")
		ret_style_opt.add_item("Минимальное")
		ret_style_opt.add_item("Полное")
		ret_style_opt.item_selected.connect(_on_style)
		sh.add_child(ret_style_opt)
		v.add_child(sh)
	var cb := Button.new()
	cb.text = "Закрыть (F1)"
	cb.pressed.connect(toggle_menu)
	v.add_child(cb)

func add_slider(v: VBoxContainer, title: String, lo: float, hi: float, step: float, val: float, cb: Callable, fmt: String) -> void:
	var h := HBoxContainer.new()
	var l := lbl(title, 14)
	l.custom_minimum_size.x = 250
	h.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.custom_minimum_size.x = 200
	s.value = val
	s.value_changed.connect(_on_slider_ui.bind(s, fmt, cb))
	h.add_child(s)
	var vl := lbl(fmt % val, 14)
	vl.custom_minimum_size.x = 72
	h.add_child(vl)
	v.add_child(h)

func _on_slider_ui(x: float, s: HSlider, fmt: String, cb: Callable) -> void:
	var vl: Label = s.get_parent().get_child(2)
	vl.text = fmt % x
	cb.call(x)

# порядок аргументов: сначала значение слайдера, потом ось (bind добавляет ось в конец)
func _on_gun_off(val: float, axis: int) -> void:
	if game == null:
		return
	if axis == 2:
		game.gunner_eye_off.z = -val
	elif axis == 0:
		game.gunner_eye_off.x = val
	else:
		game.gunner_eye_off.y = val
	game.save_settings()

func _on_pilot_off(val: float, axis: int) -> void:
	if game == null:
		return
	if axis == 2:
		game.pilot_eye_off.z = -val
	elif axis == 0:
		game.pilot_eye_off.x = val
	else:
		game.pilot_eye_off.y = val
	game.save_settings()

func _on_seat_off(val: float, axis: int) -> void:
	if game == null:
		return
	if axis == 2:
		game.gunner_seat_off.z = -val
	elif axis == 0:
		game.gunner_seat_off.x = val
	else:
		game.gunner_seat_off.y = val
	game.save_settings()

func _on_glass_scale(val: float) -> void:
	glass_r_scale = val
	if game != null:
		game.save_settings()

func _on_glass_off(val: float, axis: int) -> void:
	if axis == 0:
		glass_off.x = val
	else:
		glass_off.y = val
	if game != null:
		game.save_settings()

func _on_style(i: int) -> void:
	reticle_style = i
	if game != null:
		game.save_settings()

func _on_inv(on: bool, a: String) -> void:
	ctl.map[a].inv = on
	ctl.save_cfg()

func _on_mode(i: int) -> void:
	ctl.col_abs = (i == 0)
	ctl.save_cfg()

func _on_dz(v: float) -> void:
	ctl.dead = v
	ctl.save_cfg()

func toggle_menu() -> void:
	menu_open = not menu_open
	center.visible = menu_open
	ctl.binding = ""
	if menu_open:
		mode_opt.select(0 if ctl.col_abs else 1)
		dz_slider.set_value_no_signal(ctl.dead)
		if ret_style_opt != null:
			ret_style_opt.select(reticle_style)
		for a in Ctl.ORDER:
			inv_boxes[a].set_pressed_no_signal(ctl.map[a].inv)

func _setup_reticle() -> void:
	reticle_ui = Control.new()
	reticle_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	reticle_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	
	# Шейдер-маска, который обрезает прицел по кругу стекла
	var shader := Shader.new()
	shader.code = """
	shader_type canvas_item;
	uniform vec2 glass_center;
	uniform float glass_radius;
	
	void fragment() {
		if (distance(FRAGCOORD.xy, glass_center) > glass_radius) {
			discard;
		}
	}
	"""
	reticle_shader = ShaderMaterial.new()
	reticle_shader.shader = shader
	reticle_ui.material = reticle_shader
	add_child(reticle_ui)
	
	reticle_ui.draw.connect(_draw_reticle)

func _draw_reticle() -> void:
	if crash_msg != "" or not reticle_visible or reticle_style == 0:
		return
		
	var c := reticle_pos
	var reticle_color := Color(0.2, 1.0, 0.2, 0.8) 
	var thick := 1.5
	
	# 1. Центральная точка
	reticle_ui.draw_circle(c, 1.5, reticle_color)
	
	# 2. Малое перекрестие
	var gap := 6.0
	var line_len := 10.0 
	reticle_ui.draw_line(c + Vector2(-gap, 0), c + Vector2(-gap - line_len, 0), reticle_color, thick)
	reticle_ui.draw_line(c + Vector2(gap, 0), c + Vector2(gap + line_len, 0), reticle_color, thick)
	reticle_ui.draw_line(c + Vector2(0, -gap), c + Vector2(0, -gap - line_len), reticle_color, thick)
	reticle_ui.draw_line(c + Vector2(0, gap), c + Vector2(0, gap + line_len), reticle_color, thick)
	
	# Полный вариант: кольцо, засечки и шкала дальномера
	if reticle_style >= 2:
		var radius := 35.0
		reticle_ui.draw_arc(c, radius, 0, TAU, 32, reticle_color, thick)
		reticle_ui.draw_line(c + Vector2(-radius, 0), c + Vector2(-radius - 5, 0), reticle_color, thick)
		reticle_ui.draw_line(c + Vector2(radius, 0), c + Vector2(radius + 5, 0), reticle_color, thick)
		reticle_ui.draw_line(c + Vector2(0, -radius), c + Vector2(0, -radius - 5), reticle_color, thick)
		var ladder_start := 45.0
		var ladder_step := 8.0
		for i in range(1, 4):
			var y := c.y + ladder_start + (i - 1) * ladder_step
			var w := 12.0 - i * 2.0
			reticle_ui.draw_line(Vector2(c.x - w, y), Vector2(c.x + w, y), reticle_color, thick)
		reticle_ui.draw_circle(Vector2(c.x - 15, c.y + ladder_start), 1.0, reticle_color)
		reticle_ui.draw_circle(Vector2(c.x + 15, c.y + ladder_start), 1.0, reticle_color)
	
	# CCIP-метки вычислителя — рисуются здесь, чтобы обрезаться маской стекла
	if ball_vis:
		var bc := Color(1.0, 0.85, 0.2, 0.9)
		reticle_ui.draw_arc(ball_pos, 6.0, 0.0, TAU, 20, bc, 1.5)
		reticle_ui.draw_circle(ball_pos, 1.5, bc)
		reticle_ui.draw_line(ball_pos + Vector2(-13, 0), ball_pos + Vector2(-8, 0), bc, 1.5)
		reticle_ui.draw_line(ball_pos + Vector2(8, 0), ball_pos + Vector2(13, 0), bc, 1.5)
		reticle_ui.draw_string(font, ball_pos + Vector2(15, -8), "С-8", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, bc)
	if gun_mark_vis:
		var mc := Color(1.0, 0.8, 0.3, 0.8)
		reticle_ui.draw_arc(gun_mark, 5.0, 0.0, TAU, 20, mc, 1.5)
		reticle_ui.draw_circle(gun_mark, 1.5, mc)
		reticle_ui.draw_string(font, gun_mark + Vector2(9, -6), "ПУШКА", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, mc)

func _process(_d: float) -> void:
	adi.visible = show_panel
	adi.pitch = pitch
	adi.roll = roll
	if menu_open:
		# панель не выше окна, иначе нижние настройки обрезаются
		var max_h: float = maxf(center.size.y - 32.0, 200.0)
		var need: float = menu_v.get_combined_minimum_size().y
		menu_scroll.custom_minimum_size.y = minf(need, max_h)
		ctl.update_bind()
		dev_btn.text = "Устройство: " + ctl.device_name() + "  (нажми, чтобы сменить)"
		for a in Ctl.ORDER:
			bind_btns[a].text = "Двигайте ось…" if ctl.binding == a else "Назначить (ось %d)" % ctl.map[a].axis
	queue_redraw()
	
	# Обновление маски прицела
	if reticle_visible:
		reticle_shader.set_shader_parameter("glass_center", reticle_pos + glass_off)
		reticle_shader.set_shader_parameter("glass_radius", glass_radius * glass_r_scale)
		reticle_ui.queue_redraw()

func _draw() -> void:
	var vp_size := get_viewport_rect().size
	var x0 := vp_size.x * 0.5 - 230.0
	var y0 := vp_size.y - 150.0
	
	if show_panel:
		draw_rect(Rect2(x0, y0, 460, 140), Color(0.06, 0.075, 0.055, 0.85))
		draw_rect(Rect2(x0, y0, 460, 140), Color("3b4632"), false, 2.0)
		adi.position = Vector2(x0 + 10, y0 + 10)
		var rows := [["Скорость, км/ч", str(int(speed))], ["Высота, м", str(int(alt))], ["Верт. скорость, м/с", "%.1f" % vs], ["Курс, °", str(int(hdg))]]
		for i in 4:
			var y := y0 + 30.0 + i * 28.0
			draw_string(font, Vector2(x0 + 144, y), rows[i][0], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("b79a4a"))
			draw_string(font, Vector2(x0 + 144, y), rows[i][1], HORIZONTAL_ALIGNMENT_RIGHT, 200, 22, AMBER)
		draw_rect(Rect2(x0 + 390, y0 + 14, 18, 100), Color("6b7a45"), false, 2.0)
		draw_rect(Rect2(x0 + 390, y0 + 114 - col * 100.0, 18, col * 100.0), AMBER)
		draw_line(Vector2(x0 + 385, y0 + 65), Vector2(x0 + 413, y0 + 65), Color.WHITE, 2.0)
		draw_string(font, Vector2(x0 + 372, y0 + 134), "шаг %d%%" % int(col * 100.0), HORIZONTAL_ALIGNMENT_CENTER, 54, 13, AMBER)
	
	draw_string(font, Vector2(12, 24), "F1 джойстик · мышь/хэт — голова · C сброс зума · F4 HUD · R сброс · TAB стрелок/пилот · G пушка · F5 цели заново", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.85, 0.82, 0.7))
	if head_info != "":
		draw_string(font, Vector2(12, 84), head_info, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("9fe0ff"))
	if ctl.device() < 0:
		draw_string(font, Vector2(12, 44), "Джойстик не найден — работает клавиатура", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("ff9a6a"))
	
	if ammo_max > 0:
		var ac := AMBER if ammo > 0 else Color("ff7a5c")
		draw_string(font, Vector2(12, vp_size.y - 20), "РАКЕТЫ С-8: %d / %d" % [ammo, ammo_max], HORIZONTAL_ALIGNMENT_LEFT, -1, 22, ac)
	
	if gun_cap > 0:
		var gcol := AMBER if gun_ammo > 0 else Color("ff7a5c")
		draw_string(font, Vector2(12, vp_size.y - 48), "ПУШКА: %d / %d" % [gun_ammo, gun_cap], HORIZONTAL_ALIGNMENT_LEFT, -1, 22, gcol)
	draw_string(font, Vector2(vp_size.x - 220, 24), "Цели: %d / %d" % [tgt_alive, tgt_total], HORIZONTAL_ALIGNMENT_RIGHT, 208, 18, Color("ff9a6a"))

	# рамки целей
	for m in markers:
		var q: Vector2 = m["p"]
		var dist: float = m["d"]
		var hp: float = m["hp"]
		var s := clampf(900.0 / maxf(dist, 1.0), 6.0, 16.0)
		var tc := Color("ff6a4a")
		draw_rect(Rect2(q - Vector2(s, s), Vector2(s, s) * 2.0), tc, false, 1.5)
		draw_rect(Rect2(q.x - s, q.y + s + 3.0, s * 2.0 * hp, 3.0), tc)
		draw_string(font, q + Vector2(s + 4.0, 4.0), "%s %d м" % [m["kind"], int(dist)], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, tc)

	if seat == 1 and gun_cam:
		var sc := vp_size * 0.5
		var gc := Color(0.3, 1.0, 0.3, 0.85)
		draw_arc(sc, 60.0, 0.0, TAU, 48, gc, 1.5)
		draw_circle(sc, 1.5, gc)
		for sgn in [-1.0, 1.0]:
			draw_line(sc + Vector2(12.0 * sgn, 0), sc + Vector2(90.0 * sgn, 0), gc, 1.5)
			draw_line(sc + Vector2(0, 12.0 * sgn), sc + Vector2(0, 90.0 * sgn), gc, 1.5)
		# шкала в миллирадианах (по текущему зуму прицельной камеры)
		var ppr := vp_size.y / maxf(deg_to_rad(fov), 0.001)
		for mr: float in [-0.03, -0.02, -0.01, 0.01, 0.02, 0.03]:
			var tx := sc.x + mr * ppr
			draw_line(Vector2(tx, sc.y - 5.0), Vector2(tx, sc.y + 5.0), gc, 1.0)
			draw_string(font, Vector2(tx - 12.0, sc.y + 20.0), "%d" % int(absf(mr) * 1000.0), HORIZONTAL_ALIGNMENT_CENTER, 24, 11, gc)
		for mr: float in [-0.02, -0.01, 0.01, 0.02]:
			draw_line(Vector2(sc.x - 5.0, sc.y + mr * ppr), Vector2(sc.x + 5.0, sc.y + mr * ppr), gc, 1.0)
		# баллистическая марка пушки (вверх — поправка на падение)
		if ball_vis:
			var bc := Color(1.0, 0.85, 0.2, 0.9)
			draw_arc(ball_pos, 5.0, 0.0, TAU, 20, bc, 1.5)
			draw_line(ball_pos + Vector2(-11, 0), ball_pos + Vector2(-6, 0), bc, 1.5)
			draw_line(ball_pos + Vector2(6, 0), ball_pos + Vector2(11, 0), bc, 1.5)
		# захват цели лазерным дальномером
		if lock_vis:
			var lc := Color(1.0, 0.4, 0.2, 0.95)
			var hb := 18.0
			for sx: float in [-1.0, 1.0]:
				for sy: float in [-1.0, 1.0]:
					var corner := lock_pos + Vector2(hb * sx, hb * sy)
					draw_line(corner, corner - Vector2(8.0 * sx, 0), lc, 2.0)
					draw_line(corner, corner - Vector2(0, 8.0 * sy), lc, 2.0)
			draw_string(font, lock_pos + Vector2(hb + 5.0, -hb + 12.0), "%d м" % int(rng_dist), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, lc)
		# точка упреждения по движущейся цели
		if lead_vis:
			draw_circle(lead_pos, 2.5, Color(1.0, 0.95, 0.2))
			draw_string(font, lead_pos + Vector2(6.0, -4.0), "У", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1.0, 0.95, 0.2))
		# телеметрия вычислителя
		if rng_valid:
			draw_string(font, Vector2(0, 48), "Д %d м · t %.1f с" % [int(rng_dist), tof], HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 14, Color(0.3, 1.0, 0.3, 0.9))
		draw_string(font, Vector2(0, vp_size.y - 24), "СТРЕЛОК · камера пушки · зум x%.1f · азимут %+.0f° возвышение %+.0f° · ЛКМ пушка · F ракеты · колесо зум · отпусти ПКМ — в кабину" % [80.0 / fov, rad_to_deg(gun_yaw), rad_to_deg(gun_pitch)], HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 14, gc)
	elif seat == 1:
		draw_string(font, Vector2(0, vp_size.y - 24), "СТРЕЛОК · в кабине · зажми ПКМ — камера из пушки (там наводка и огонь) · ЛКМ пушка · F ракеты · TAB к пилоту", HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 14, Color(0.3, 1.0, 0.3, 0.85))
		if gun_limited:
			draw_string(font, Vector2(0, vp_size.y * 0.5 + 110.0), "ПРЕДЕЛ НАВОДКИ", HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 18, Color("ffb000"))
	elif seat == 0:
		draw_string(font, Vector2(0, vp_size.y - 24), "ПИЛОТ · ЛКМ/пробел ракеты · G пушка · ПКМ (удерж.) зум · колесо зум · C сброс зума · TAB к стрелку", HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 14, Color(0.3, 1.0, 0.3, 0.85))

	# --- БЛОК АВАРИИ ---
	if crash_msg != "":
		draw_rect(Rect2(Vector2.ZERO, vp_size), Color(0.16, 0.03, 0.02, 0.8))
		draw_string(font, Vector2(0, vp_size.y * 0.5 - 20), "Авария", HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 42, Color("ff7a5c"))
		draw_string(font, Vector2(0, vp_size.y * 0.5 + 20), crash_msg, HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 18, Color.WHITE)
		draw_string(font, Vector2(0, vp_size.y * 0.5 + 54), "R или кнопка 1 на джойстике — взлететь снова", HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 16, Color(0.9, 0.85, 0.7))
