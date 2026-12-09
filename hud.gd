extends Control
# Приборы + экран настройки джойстика (F1) + живая карта войны кампании (map.gd, хост).


const Ctl = preload("res://ctl.gd")
const Weapons = preload("res://weapons.gd")

const Terrain = preload("res://terrain.gd")
const Damage = preload("res://damage.gd")
const StratMap = preload("res://map.gd")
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
var dmg                     # damage.gd, выставляет view.setup; null — панели повреждений нет
var ammo := 0
var ammo_max := 0
var seat := 0                   # 0 — пилот, 1 — стрелок
var gun_ammo := 0
var gun_cap := 0
var gun_yaw := 0.0
var gun_pitch := 0.0
var gun_limited := false
var shell := 0                  # выбранный снаряд пушки (Weapons.SHELL_*)
var atgm := 0                   # боезапас ПТУР
var atgm_cap := 0
var free_look := false          # активен свободный обзор (левый Alt)
var fov := 80.0
var tgt_alive := 0
var tgt_total := 0
var kills := [0, 0]             # сбито по ролям: [пилот, стрелок]
var kill_log: Array = []        # журнал уничтоженных вертолётом: [{kind, killer, t}]
var map_open := false           # карта на M
var units: Array = []           # юниты для карты: [{p, alive, friend}]
var heli_pos := Vector2.ZERO
var heli_fwd := Vector2(0, 1)
var obs_pos := Vector2.ZERO
var thermal := false            # активен тепловизор стрелка (N)
var heat_spots: Array = []      # «горячие» юниты в кадре: [{p: Vector2, r: float}]

# Прицельный комплекс: баллистические марки, захват, упреждение
var rng_valid := false
var rng_dist := -1.0
var rng_id := -1
var ball_vis := false
var ball_pos := Vector2.ZERO
var ball_kind := ""
var tof := 0.0
var pilot_gun_vis := false      # прицел стрелка проецируется на ИЛС пилота
var pilot_gun_pos := Vector2.ZERO

# Переменные для прицела
var glass_poly := PackedVector2Array()   # экранный контур стекла (проецируется из модели)
var reticle_visible := false
var game                          # view.gd — для коопа и статуса сети
var main_ref                      # main.gd — «Выйти в меню» (to_menu живёт там)
var obs_btn: Button               # кнопка «Наблюдатель» (видна только в соло)
var gun_cam := false               # стрелок сейчас в камере из пушки (зажата ПКМ)
var start_open := true             # стартовый экран выбора режима ещё не закрыт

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
var ip_edit: LineEdit
var port_edit: LineEdit
var net_status: Label

var terrain                     # terrain.gd — для карты (дороги, константы)
var thermal_rect: ColorRect
var road_lines: Array = []
var map_overlay: Control              # полноэкранный оверлей карты войны (шаг 5)
var map_info: Label
var log_overlay: Control              # полноэкранный оверлей журнала войны (шаг 6)
var log_box: Label                    # текст журнала (пушит main.gd, только хост кампании)
var strat_map                         # map.gd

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
	terrain = Terrain.new()
	road_lines = terrain.roads()
	build_thermal()
	build_menu()
	build_map_overlay()
	build_log_overlay()

# Стартовый экран переехал в menu.gd (главное меню); здесь только флаг для гейтов ввода
func close_start() -> void:
	start_open = false

func open_start() -> void:
	start_open = true

func toggle_terrain_map() -> void:
	map_open = not map_open

func _on_to_menu() -> void:
	if main_ref != null:
		main_ref.to_menu()

# Кнопка «Наблюдатель» в меню F1 (соло): свободный полёт ↔ пилот
func _on_observer() -> void:
	if game != null:
		game.toggle_observer()

func build_thermal() -> void:
	# Неидеальный тепловизор стрелка: экранный шейдер поверх мира, под прицелами HUD
	thermal_rect = ColorRect.new()
	add_child(thermal_rect)
	thermal_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	thermal_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	thermal_rect.show_behind_parent = true
	thermal_rect.visible = false
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;

float hash(vec2 p) {
\treturn fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
\tvec3 c = textureLod(screen_tex, SCREEN_UV, 0.5).rgb;
\tfloat lum = dot(c, vec3(0.35, 0.5, 0.15));
\tfloat v = clamp(lum, 0.0, 1.0) * 0.18;
\tv += (hash(SCREEN_UV * vec2(1280.0, 720.0)) - 0.5) * 0.05;
\tvec2 d = SCREEN_UV - 0.5;
\tv -= dot(d, d) * 0.9;
\tv -= 0.05 * sin(SCREEN_UV.y * 480.0 * 3.14159);
\tvec3 col = mix(vec3(0.02, 0.05, 0.02), vec3(0.25, 0.4, 0.22), clamp(v, 0.0, 1.0));
\tCOLOR = vec4(col, 1.0);
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	thermal_rect.material = m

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
	if game != null and game.net != null:
		v.add_child(HSeparator.new())
		v.add_child(lbl("Кооп (пилот + стрелок)", 18))
		var nh := HBoxContainer.new()
		ip_edit = LineEdit.new()
		ip_edit.text = "127.0.0.1"
		ip_edit.custom_minimum_size.x = 150
		nh.add_child(ip_edit)
		port_edit = LineEdit.new()
		port_edit.text = "%d" % game.net.DEFAULT_PORT
		port_edit.custom_minimum_size.x = 70
		nh.add_child(port_edit)
		var hb := Button.new()
		hb.text = "Хост (пилот)"
		hb.pressed.connect(_on_net_host)
		nh.add_child(hb)
		var join_btn := Button.new()
		join_btn.text = "Подключиться (стрелок)"
		join_btn.pressed.connect(_on_net_join)
		nh.add_child(join_btn)
		v.add_child(nh)
		var lb := Button.new()
		lb.text = "Выйти из коопа"
		lb.pressed.connect(_on_net_leave)
		v.add_child(lb)
		net_status = lbl(game.net.status_text(), 13)
		net_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		net_status.custom_minimum_size.x = 460
		v.add_child(net_status)

	obs_btn = Button.new()
	obs_btn.text = "Наблюдатель (свободный обзор)"
	obs_btn.custom_minimum_size.x = 460
	obs_btn.pressed.connect(_on_observer)
	v.add_child(obs_btn)

	var wb := Button.new()
	wb.text = "Выйти в меню"
	wb.pressed.connect(_on_to_menu)
	v.add_child(wb)
	v.add_child(HSeparator.new())
	var mb := Button.new()
	mb.text = "Карта войны"
	mb.custom_minimum_size.x = 460
	mb.pressed.connect(toggle_map)
	v.add_child(mb)
	var jb := Button.new()
	jb.text = "Журнал войны"
	jb.custom_minimum_size.x = 460
	jb.pressed.connect(toggle_log)
	v.add_child(jb)
	var cb := Button.new()
	cb.text = "Закрыть (F1)"
	cb.pressed.connect(toggle_menu)
	v.add_child(cb)

func _on_inv(on: bool, a: String) -> void:
	ctl.map[a].inv = on
	ctl.save_cfg()

func _on_mode(i: int) -> void:
	ctl.col_abs = (i == 0)
	ctl.save_cfg()

func _on_dz(v: float) -> void:
	ctl.dead = v
	ctl.save_cfg()

func _net_port() -> int:
	var p := port_edit.text.strip_edges().to_int()
	return clampi(p, 1, 65535) if p > 0 else game.net.DEFAULT_PORT

func _on_net_host() -> void:
	if game == null or game.net == null:
		return
	game.net.host_game(_net_port())

func _on_net_join() -> void:
	if game == null or game.net == null:
		return
	game.net.join_game(ip_edit.text.strip_edges(), _net_port())

func _on_net_leave() -> void:
	if game == null or game.net == null:
		return
	game.net.leave()

# Живая карта войны (шаг 5): данные пушит main.gd каждый кадр открытого меню F1 —
# только хост кампании; всем остальным map.gd рисует сообщение о недоступности.
func build_map_overlay() -> void:
	map_overlay = Control.new()
	map_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	map_overlay.visible = false
	add_child(map_overlay)
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.04, 0.03, 0.9)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	map_overlay.add_child(bg)
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	map_overlay.add_child(cc)
	var panel := PanelContainer.new()
	cc.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	v.add_child(lbl("Карта войны", 24))
	map_info = lbl("", 13)
	map_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	map_info.custom_minimum_size = Vector2(900, 0)
	v.add_child(map_info)
	strat_map = StratMap.new()
	strat_map.custom_minimum_size = Vector2(940, 540)
	v.add_child(strat_map)
	var cb := Button.new()
	cb.text = "Закрыть карту"
	cb.pressed.connect(toggle_map)
	v.add_child(cb)

func toggle_map() -> void:
	if map_overlay != null:
		map_overlay.visible = not map_overlay.visible
		if map_overlay.visible and log_overlay != null:
			log_overlay.visible = false
		strat_map.queue_redraw()

# Журнал войны (шаг 6): живой текст из campaign.state, пушит main.gd (только хост кампании)
func build_log_overlay() -> void:
	log_overlay = Control.new()
	log_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	log_overlay.visible = false
	add_child(log_overlay)
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.04, 0.03, 0.9)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	log_overlay.add_child(bg)
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	log_overlay.add_child(cc)
	var panel := PanelContainer.new()
	cc.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	v.add_child(lbl("Журнал войны", 24))
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(940, 540)
	v.add_child(sc)
	log_box = lbl("", 14)
	log_box.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	log_box.custom_minimum_size = Vector2(900, 0)
	sc.add_child(log_box)
	var cb := Button.new()
	cb.text = "Закрыть журнал"
	cb.pressed.connect(toggle_log)
	v.add_child(cb)

func toggle_log() -> void:
	if log_overlay != null:
		log_overlay.visible = not log_overlay.visible
		if log_overlay.visible and map_overlay != null:
			map_overlay.visible = false

func set_log_data(text: String) -> void:
	if log_overlay != null and log_overlay.visible and log_box != null:
		log_box.text = text

func set_map_data(st: Dictionary, info: String, hc := false, spotted := [], live := []) -> void:
	if map_overlay != null and map_overlay.visible:
		strat_map.set_state(st, info, hc, spotted, live)
		map_info.text = info

func toggle_menu() -> void:
	menu_open = not menu_open
	center.visible = menu_open
	if map_overlay != null:
		map_overlay.visible = false
	if log_overlay != null:
		log_overlay.visible = false
	ctl.binding = ""
	if obs_btn != null:
		obs_btn.visible = game != null and game.net.is_solo()
	if menu_open:
		mode_opt.select(0 if ctl.col_abs else 1)
		dz_slider.set_value_no_signal(ctl.dead)
		for a in Ctl.ORDER:
			inv_boxes[a].set_pressed_no_signal(ctl.map[a].inv)

func draw_reticle() -> void:
	if crash_msg != "" or not reticle_visible or seat != 0 or _glass_clip.size() < 3:
		return

	# Оранжевая марка баллистического вычислителя.
	# Размеры заданы в экранных пикселях и не меняются при зуме.
	if ball_vis:
		draw_set_transform_matrix(Transform2D.IDENTITY)

		var bc := Color(1.0, 0.85, 0.2, 0.9)
		var k := _hud_zoom()
		var gap := 5.0 * k
		var arm_h := 21.0 * k
		var arm_v := 21.0 * k
		var lw := 2.0 * k
		var dot_r := 1.5 * k      # радиус точки, растёт при зуме вместе с прицелом

		var lines: Array = [
			[Vector2(-gap, 0), Vector2(-arm_h, 0)],
			[Vector2(gap, 0), Vector2(arm_h, 0)],
			[Vector2(0, -gap), Vector2(0, -arm_v)],
			[Vector2(0, gap), Vector2(0, arm_v)]
		]

		for line_data in lines:
			var a: Vector2 = ball_pos + line_data[0]
			var b: Vector2 = ball_pos + line_data[1]
			var clip: Vector2 = _clip01(a, b)
			if clip.x <= clip.y:
				var delta: Vector2 = b - a
				draw_line(a + delta * clip.x, a + delta * clip.y, bc, lw)

		# Центральная точка: круг, виден только пока целиком лежит на стекле
		# (проверка тем же _clip01 по горизонтали и вертикали).
		var ch: Vector2 = _clip01(ball_pos + Vector2(-dot_r, 0), ball_pos + Vector2(dot_r, 0))
		var cv: Vector2 = _clip01(ball_pos + Vector2(0, -dot_r), ball_pos + Vector2(0, dot_r))
		if ch.x <= 0.001 and ch.y >= 0.999 and cv.x <= 0.001 and cv.y >= 0.999:
			draw_circle(ball_pos, dot_r, bc)
			
				# Шкала дальности: тонкая дуга 0…4000 м, деления внутрь, стрелка-маркер текущей дальности.
				# Шкала дальности: тонкая дуга, деления внутрь, маленькая скруглённая стрелка-маркер.
		if rng_valid:
			var R := 30.0 * k
			var a0 := -PI * 0.5
			var span := deg_to_rad(110.0)
			var max_rng := 4000.0
			var frac := clampf(rng_dist / max_rng, 0.0, 1.0)
			var sw := lw * 0.5                   # тонкая линия для дуги и делений
			_arc_clipped(ball_pos, R, a0, a0 + span, bc, sw, 24)

			for i in 9:
				var ang_t := a0 + span * float(i) / 8.0
				var dv_t := Vector2(cos(ang_t), sin(ang_t))
				var p1 := ball_pos + dv_t * R
				var p2 := ball_pos + dv_t * (R - 3.0 * k)
				var tc: Vector2 = _clip01(p1, p2)
				if tc.x <= tc.y:
					draw_line(p1.lerp(p2, tc.x), p1.lerp(p2, tc.y), bc, sw)

			# равносторонний треугольник: сторона 5·k, высота ≈ 4.33·k
			var ang_m := a0 + span * frac
			var dv_m := Vector2(cos(ang_m), sin(ang_m))
			var side_m := dv_m.orthogonal()
			var tip_m := ball_pos + dv_m * (R - 1.0 * k)
			var base_m := tip_m - dv_m * (4.33 * k)
			var tri := _rounded_poly(PackedVector2Array([
				tip_m,
				base_m + side_m * 2.5 * k,
				base_m - side_m * 2.5 * k
			]), 1.0 * k)
			var tri_ok := true
			for tp in tri:
				if not Geometry2D.is_point_in_polygon(tp, _glass_clip):
					tri_ok = false
					break
			if tri_ok:
				draw_colored_polygon(tri, bc)

		# Стрелка у края стекла, если расчётная марка вышла за его пределы.
		if not Geometry2D.is_point_in_polygon(ball_pos, _glass_clip):
			var direction := ball_pos - _glass_ctr
			if direction.length() > 1.0:
				direction = direction.normalized()
				var segment := _clip_seg(_glass_ctr, _glass_ctr + direction * 6000.0, _glass_clip)
				if segment.size() == 2:
					var tip: Vector2 = segment[1]
					var side := direction.orthogonal()
					draw_colored_polygon(PackedVector2Array([
						tip,
						tip - direction * 14.0 + side * 6.0,
						tip - direction * 14.0 - side * 6.0
					]), bc)

	# Зелёная марка стрелка на ИЛС пилота — рисуется один раз.
	if pilot_gun_vis:
		var pc := Color(0.45, 1.0, 0.5, 0.9)
		if Geometry2D.is_point_in_polygon(pilot_gun_pos, _glass_clip):
			draw_line(pilot_gun_pos + Vector2(-16, 0), pilot_gun_pos + Vector2(-5, 0), pc, 2.0)
			draw_line(pilot_gun_pos + Vector2(5, 0), pilot_gun_pos + Vector2(16, 0), pc, 2.0)
			draw_line(pilot_gun_pos + Vector2(0, -16), pilot_gun_pos + Vector2(0, -5), pc, 2.0)
			draw_line(pilot_gun_pos + Vector2(0, 5), pilot_gun_pos + Vector2(0, 16), pc, 2.0)
		else:
			var center := _glass_ctr
			var direction := pilot_gun_pos - center
			if direction.length() > 1.0:
				direction = direction.normalized()
				var segment := _clip_seg(center, center + direction * 6000.0, _glass_clip)
				if segment.size() == 2:
					var tip: Vector2 = segment[1]
					var side := direction.orthogonal()
					draw_colored_polygon(PackedVector2Array([
						tip,
						tip - direction * 16.0 + side * 7.0,
						tip - direction * 16.0 - side * 7.0
					]), pc)

func _clip_seg(a: Vector2, b: Vector2, poly: PackedVector2Array) -> Array:
	# Лианг-Барски по выпуклому контуру: возвращает [p0, p1] видимой части отрезка
	var n := poly.size()
	if n < 3:
		return []
	var ctr := Vector2.ZERO
	for p in poly:
		ctr += p
	ctr /= float(n)
	var t0 := 0.0
	var t1 := 1.0
	var d := b - a
	for i in n:
		var v0 := poly[i]
		var e := poly[(i + 1) % n] - v0
		var nn := Vector2(e.y, -e.x)
		if (ctr - v0).dot(nn) < 0.0:
			nn = -nn
		var den := d.dot(nn)
		var num := (v0 - a).dot(nn)
		if absf(den) < 0.000001:
			if num > 0.0:
				return []
			continue
		var tt := num / den
		if den > 0.0:
			t0 = maxf(t0, tt)
		else:
			t1 = minf(t1, tt)
	if t0 > t1:
		return []
	return [a + d * t0, a + d * t1]
	
# Дуга из отрезков, каждый обрезается стеклом тем же _clip01, что и перекрестие.
func _arc_clipped(c: Vector2, r: float, a0: float, a1: float, col: Color, w: float, steps: int) -> void:
	var prev := c + Vector2(cos(a0), sin(a0)) * r
	for i in range(1, steps + 1):
		var ang := lerpf(a0, a1, float(i) / float(steps))
		var cur := c + Vector2(cos(ang), sin(ang)) * r
		var clip: Vector2 = _clip01(prev, cur)
		if clip.x <= clip.y:
			draw_line(prev.lerp(cur, clip.x), prev.lerp(cur, clip.y), col, w)
		prev = cur
		
# Выпуклый многоугольник со скруглёнными углами (радиус r).
func _rounded_poly(pts: PackedVector2Array, r: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := pts.size()
	for i in n:
		var v := pts[i]
		var to_prev := (pts[(i - 1 + n) % n] - v).normalized()
		var to_next := (pts[(i + 1) % n] - v).normalized()
		var p_in := v + to_prev * r
		var p_out := v + to_next * r
		for s in 5:
			var t := float(s) / 4.0
			out.append(p_in.lerp(v, t).lerp(v.lerp(p_out, t), t))   # квадратичная кривая Безье
	return out

func _process(_d: float) -> void:
	thermal_rect.visible = thermal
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
		if net_status != null and game != null and game.net != null:
			net_status.text = game.net.status_text()
			if game.net.ping_ms >= 0:
				net_status.text += "  ·  пинг %d мс" % game.net.ping_ms
	_update_glass_cache()
	queue_redraw()
	
# Коллимированный HUD: при сужении поля зрения символы растут вместе со стеклом,
# сохраняя угловой размер. 80° — опорное (начальное) поле зрения.
func _hud_zoom() -> float:
	return tan(deg_to_rad(40.0)) / maxf(tan(deg_to_rad(fov) * 0.5), 0.001)

func _draw() -> void:
	var vp_size := get_viewport_rect().size
	if thermal:
		for hs in heat_spots:
			var hp: Vector2 = hs["p"]
			var hr: float = hs["r"]
			draw_circle(hp, hr * 2.2, Color(0.9, 1.0, 0.7, 0.18))
			draw_circle(hp, hr * 1.4, Color(1.0, 0.95, 0.6, 0.45))
			draw_circle(hp, hr, Color(1.0, 1.0, 0.92, 0.95))
	draw_reticle()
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
		# панель живучести узлов (двигатели, ротор, хвост, турель) — рядом с основной
		if dmg != null and not dmg.intact():
			var bx := x0 + 470.0
			draw_rect(Rect2(bx, y0, 150, 140), Color(0.06, 0.075, 0.055, 0.85))
			draw_rect(Rect2(bx, y0, 150, 140), Color("3b4632"), false, 2.0)
			draw_string(font, Vector2(bx + 10, y0 + 22), "ЖИВУЧЕСТЬ УЗЛОВ", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("b79a4a"))
			for i in dmg.cond.size():
				var c: float = dmg.cond[i]
				var y: float = y0 + 44.0 + i * 20.0
				var pc := AMBER if c > 0.5 else (Color("ff9a6a") if c > Damage.JAM_THRESHOLD else Color("ff7a5c"))
				draw_string(font, Vector2(bx + 10, y), Damage.PART_NAMES[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("b79a4a"))
				draw_rect(Rect2(bx + 82, y - 9.0, 58, 9), Color("6b7a45"), false, 1.0)
				if c > 0.0:
					draw_rect(Rect2(bx + 82, y - 9.0, 58.0 * c, 9), pc)
	
	# плашка отказов — видна и при скрытой панели (F4)
	if dmg != null and not dmg.intact():
		var ft: String = dmg.failed_text()
		if ft != "":
			draw_string(font, Vector2(0, y0 - 12.0), "ОТКАЗ: " + ft, HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 16, Color("ff7a5c"))
	
	draw_string(font, Vector2(12, 24), "F1 джойстик · мышь — управление · ЛКAlt — свободный обзор · C сброс зума · F4 HUD · R сброс · TAB место · M карта · G пушка · F снаряд · F5 цели заново · 1—5 урон узлов (соло)", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.85, 0.82, 0.7))
	if head_info != "":
		draw_string(font, Vector2(12, 84), head_info, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("9fe0ff"))
	if ctl.device() < 0:
		draw_string(font, Vector2(12, 44), "Джойстик не найден — работает клавиатура", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("ff9a6a"))
	
	if free_look:
		draw_string(font, Vector2(0, 66), "СВОБОДНЫЙ ОБЗОР", HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 16, Color("9fe0ff"))
	draw_string(font, Vector2(vp_size.x - 220, 24), "Цели: %d / %d" % [tgt_alive, tgt_total], HORIZONTAL_ALIGNMENT_RIGHT, 208, 18, Color("ff9a6a"))
	if game != null and game.net != null and not game.net.is_solo():
		draw_string(font, Vector2(vp_size.x - 220, 44), "Сбито: пилот %d · стрелок %d" % [kills[0], kills[1]], HORIZONTAL_ALIGNMENT_RIGHT, 208, 14, Color("ffd08a"))
	else:
		draw_string(font, Vector2(vp_size.x - 220, 44), "Сбито: %d" % (int(kills[0]) + int(kills[1])), HORIZONTAL_ALIGNMENT_RIGHT, 208, 14, Color("ffd08a"))
	if game != null and game.net != null and not game.net.is_solo():
		var pms: int = game.net.ping_ms
		if pms >= 0:
			var pc := Color("6dd06a") if pms < 80 else (Color("ffd06a") if pms < 200 else Color("ff7a5c"))
			draw_string(font, Vector2(vp_size.x - 220, 64), "Пинг: %d мс" % pms, HORIZONTAL_ALIGNMENT_RIGHT, 208, 14, pc)
		else:
			draw_string(font, Vector2(vp_size.x - 220, 64), "Пинг: …", HORIZONTAL_ALIGNMENT_RIGHT, 208, 14, Color("8a9478"))


	# журнал уничтоженных вертолётом (новейшие сверху)
	var ly := 104.0
	var shown := 0
	for i in range(kill_log.size() - 1, -1, -1):
		if shown >= 6:
			break
		var e: Dictionary = kill_log[i]
		var who := "—"
		if int(e["killer"]) == 0:
			who = "пилот"
		elif int(e["killer"]) == 1:
			who = "стрелок"
		draw_string(font, Vector2(12, ly), "%s уничтожен · %s" % [e["kind"], who], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1.0, 0.75, 0.5))
		ly += 18.0
		shown += 1

	if seat == 1 and gun_cam:
		var sc := vp_size * 0.5
		var gc := Color(0.3, 1.0, 0.3, 0.85)
		draw_arc(sc, 60.0, 0.0, TAU, 48, gc, 1.5)
		draw_circle(sc, 1.5, gc)
		for sgn in [-1.0, 1.0]:
			draw_line(sc + Vector2(12.0 * sgn, 0), sc + Vector2(90.0 * sgn, 0), gc, 1.5)
			draw_line(sc + Vector2(0, 12.0 * sgn), sc + Vector2(0, 90.0 * sgn), gc, 1.5)
		# шкала в миллирадианах (по текущему зуму прицельной камеры)
		var ppr := vp_size.y / maxf(deg_to_rad(80.0), 0.001)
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
		# телеметрия вычислителя
		if rng_valid:
			draw_string(font, Vector2(0, 48), "Д %d м · t %.1f с" % [int(rng_dist), tof], HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 14, Color(0.3, 1.0, 0.3, 0.9))
		draw_string(font, Vector2(0, vp_size.y - 24), "СТРЕЛОК · камера пушки · зум x%.1f · азимут %+.0f° возвышение %+.0f° · ЛКМ огонь · F снаряд/ПТУР · N тепловизор · колесо зум · ПКМ — назад в кабину" % [80.0 / fov, rad_to_deg(gun_yaw), rad_to_deg(gun_pitch)], HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 14, gc)
	elif seat == 1:
		draw_string(font, Vector2(0, vp_size.y - 24), "СТРЕЛОК · в кабине · ПКМ — камера из пушки вкл/выкл (наводка и огонь) · ЛКМ пушка/ПТУР · F снаряд · T стабилизатор · N тепловизор · кн. 1 джойстика — ракеты · TAB место", HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 14, Color(0.3, 1.0, 0.3, 0.85))
		if gun_limited:
			draw_string(font, Vector2(0, vp_size.y * 0.5 + 110.0), "ПРЕДЕЛ НАВОДКИ", HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 18, Color("ffb000"))
	elif seat == 0:
		draw_string(font, Vector2(0, vp_size.y - 24), "ПИЛОТ · мышь — управление · ЛКAlt — свободный обзор · ЛКМ/пробел ракеты · G пушка · F снаряд · ПКМ — зум · TAB место", HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 14, Color(0.3, 1.0, 0.3, 0.85))
	elif seat == 2:
		draw_string(font, Vector2(0, vp_size.y - 24), "НАБЛЮДАТЕЛЬ · мышь — обзор · WASD · E/Q вверх/вниз · Shift быстрее · M карта · TAB к пилоту", HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 14, Color(0.3, 1.0, 0.3, 0.85))

	# --- БЛОК АВАРИИ ---
	if crash_msg != "":
		draw_rect(Rect2(Vector2.ZERO, vp_size), Color(0.16, 0.03, 0.02, 0.8))
		draw_string(font, Vector2(0, vp_size.y * 0.5 - 20), "Авария", HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 42, Color("ff7a5c"))
		draw_string(font, Vector2(0, vp_size.y * 0.5 + 20), crash_msg, HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 18, Color.WHITE)
		draw_string(font, Vector2(0, vp_size.y * 0.5 + 54), "R или кнопка 1 на джойстике — взлететь снова", HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 16, Color(0.9, 0.85, 0.7))
	if map_open:
		_draw_map(vp_size)

func _draw_map(vp: Vector2) -> void:
	var ms := minf(vp.x, vp.y) * 0.78
	var mc := vp * 0.5
	var sc := ms / float(Terrain.SIZE)
	draw_rect(Rect2(mc - Vector2(ms, ms) * 0.5 - Vector2(8, 8), Vector2(ms, ms) + Vector2(16, 16)), Color(0.08, 0.16, 0.24, 0.88))
	draw_circle(mc, Terrain.SEA_END * sc, Color(0.1, 0.22, 0.32, 0.95))
	draw_circle(mc, Terrain.SEA_START * sc, Color(0.22, 0.3, 0.16, 0.95))
	for shore in Terrain.lake_shores():
		var lp := PackedVector2Array()
		for p in shore:
			lp.append(mc + p * sc)
		if lp.size() >= 2:
			draw_colored_polygon(lp, Color(0.1, 0.22, 0.32, 0.9))
	for pts in road_lines:
		var pp := PackedVector2Array()
		for p in pts:
			pp.append(mc + p * sc)
		if pp.size() >= 2:
			draw_polyline(pp, Color(0.5, 0.47, 0.4, 0.9), 1.5)
	for u in units:
		var up: Vector2 = mc + Vector2(u["p"]) * sc
		if not u["alive"]:
			continue
		draw_circle(up, 3.0, Color(0.1, 0.1, 0.12) if u["friend"] else Color(0.2, 0.9, 0.25))
	if seat == 2:
		draw_circle(mc + obs_pos * sc, 3.5, Color.WHITE)
	else:
		var hp2 := mc + heli_pos * sc
		var ang := atan2(heli_fwd.y, heli_fwd.x)
		draw_set_transform(hp2, ang, Vector2.ONE)
		draw_colored_polygon(PackedVector2Array([Vector2(9, 0), Vector2(-6, 6), Vector2(-6, -6)]), Color(1.0, 0.85, 0.2))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	draw_string(font, mc + Vector2(-ms, -ms) * 0.5 - Vector2(0, 22), "КАРТА · M — закрыть", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.85, 0.92, 1.0))


var _glass_ctr := Vector2.ZERO
var _glass_clip := PackedVector2Array()

# Неаллоцирующая обрезка: возвращает (t0, t1), t0 > t1 — невидим.
func _clip01(a: Vector2, b: Vector2) -> Vector2:
	var n := _glass_clip.size()
	var t0 := 0.0
	var t1 := 1.0
	var dd := b - a
	for i in n:
		var v0 := _glass_clip[i]
		var e := _glass_clip[(i + 1) % n] - v0
		var nn := Vector2(e.y, -e.x)
		if (_glass_ctr - v0).dot(nn) < 0.0:
			nn = -nn
		var den := dd.dot(nn)
		if absf(den) < 1e-6:
			if (v0 - a).dot(nn) > 0.0:
				return Vector2(1.0, 0.0)
			continue
		var tt := (v0 - a).dot(nn) / den
		if den > 0.0:
			t0 = maxf(t0, tt)
		else:
			t1 = minf(t1, tt)
	return Vector2(t0, t1)

func _update_glass_cache() -> void:
	if glass_poly.size() < 3:
		return
	_glass_ctr = Vector2.ZERO
	for p in glass_poly:
		_glass_ctr += p
	_glass_ctr /= float(glass_poly.size())
	_glass_clip = glass_poly.duplicate()
