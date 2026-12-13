extends Node3D

const Scenery = preload("res://scenery.gd")
# Вертолёт Ми-35М целиком, прямо из Mi-35M.obj (материалы и текстуры подтягивает импорт Godot из .mtl).
# Здесь только: поставить нос в -Z, опустить колёса на землю и сделать остекление прозрачным.

const MODELS := ["res://assets/mi-35m/source/Mi-35M.obj"]
const TURRET_MODEL := "res://assets/mi-35m/source/turret.obj"   # вырезано из Mi-35M.obj (tools/split_turret.py)
const GUN_MODEL := "res://assets/mi-35m/source/gun.obj"
const OPTIC_TURRET_MODEL := "res://assets/mi-35m/source/optic_turret.obj"  # основание прицела (tools/split_optic.py)
const OPTIC_GUN_MODEL := "res://assets/mi-35m/source/optic_gun.obj"       # головка камеры стрелка
const ROTOR_MAIN_MODEL := "res://assets/mi-35m/source/rotor_main.obj"   # несущий винт (tools/split_rotors.py)
const ROTOR_TAIL_MODEL := "res://assets/mi-35m/source/rotor_tail.obj"   # рулевой винт (tools/split_rotors.py)
const GEAR := 1.9              # как в main.gd
const WHEEL_BOTTOM := -2.17    # низ основных колёс в исходной модели
const GLASS := "2dabbeb3-a5e0-4f56-bc47-dd1bdedaf622"   # материал остекления

# Пивоты в осях исходной модели (нос +Z). Ось Y у узла турели вертикальная,
# пушка вращается по тангажу вокруг локальной X. Значения подобраны по кольцу турели и щекам пушки.
const TURRET_PIVOT := Vector3(0.0124, 0.0, 5.4548)    # ось рыскания турели (важны только x/z)
const GUN_PIVOT := Vector3(0.0124, -1.470, 5.452)     # ось тангажа пушки (trunnion)
# Положения дула в осях модели (из маркеров gun_muzzle_right/left), пушка локально относительно GUN_PIVOT
const MUZZLE_R := Vector3(-0.0274, -1.4584, 6.6984) - GUN_PIVOT
const MUZZLE_L := Vector3(0.0535, -1.4572, 6.6987) - GUN_PIVOT
# Пивоты физической камеры стрелка (прицела) в осях исходной модели: каждый вращается вокруг своего центра
const OPTIC_TURRET_PIVOT := Vector3(-0.5431, -1.7173, 4.6452)  # основание: своя ось рысканья
const OPTIC_GUN_PIVOT := Vector3(-0.5431, -1.8011, 4.7403)     # головка камеры: своя ось рысканья + тангаж
const OPTIC_EYE := Vector3(0.0, 0.04, 0.276)   # «глаз» — центр линзы головки в локальных осях optic_gun.obj
# Пивоты винтов в осях исходной модели (нос +Z) — центры вырезанных втулок (tools/split_rotors.py).
# mesh'и центрированы вокруг нуля, поэтому узел ставится в пивот, а mesh лежит внутри без сдвига.
const ROTOR_MAIN_PIVOT := Vector3(-0.186131, 1.917330, -0.733028)   # несущий: вращение вокруг Y
const ROTOR_TAIL_PIVOT := Vector3(0.710855, 2.124516, -11.108792)   # рулевой: диск в плоскости YZ, вращение вокруг X
# Чистая визуализация: скорость из i_col (уже в снапшоте — синхронизация автоматом), фаза локальная.
const ROTOR_MAIN_SPIN := 45.0   # рад/с на полной тяге (завышено против реальных ~290 об/мин, чтобы лопасти сливались)
const ROTOR_TAIL_RATIO := 4.6   # рулевой крутится быстрее несущего
const ROTOR_SPINUP := 1.6       # инерция раскрутки/остановки, 1/с
const ROTOR_IDLE := 0.6         # рад/с на авторотации (после остановки двигателя)
const ROTOR_BLUR_SPEED := 4.0   # с какой скорости вращения лопасти начинают таять (рад/с)
const ROTOR_BLUR_FULL := 12.0   # скорость полного размытия (рад/с)
const ROTOR_FADE := 0.97        # максимальная прозрачность лопастей в размытии (почти невидимы)
const FLASH_LIFE := 0.07       # жизнь вспышки в дуле, с

var turret_node: Node3D
var gun_node: Node3D
var optic_node: Node3D         # основание прицела: вращается по рысканью на месте
var optic_cam_node: Node3D     # головка камеры: рысканье
var optic_pitch_node: Node3D   # головка камеры: тангаж
var optic_base_mesh: MeshInstance3D
var optic_head_mesh: MeshInstance3D
var gun_yaw := 0.0
var gun_pitch := 0.0
var flash_mesh: SphereMesh
var flash_mat: StandardMaterial3D
var gun_flash: Array = []      # по узлу на ствол, дети gun_node — двигаются вместе с пушкой без запаздывания
var rotor_main_node: Node3D    # несущий винт: вращается вокруг локальной Y
var rotor_tail_node: Node3D    # рулевой винт: вращается вокруг локальной X
var rotor_main_blades: MeshInstance3D
var rotor_tail_blades: MeshInstance3D
var rotor_speed := 0.0         # текущая угловая скорость (с инерцией раскрутки)
var rotor_angle := 0.0         # накопленная фаза, рад

const Display = preload("res://assets/mi-35m/flight_display.gd")
var flight_display: Display
var right_display: Display
var _panel_finish: ShaderMaterial
var knee: MeshInstance3D
var knee_map: Display

func _make_display() -> Display:
	var screen := SubViewport.new()
	screen.size = Vector2i(448, 336)
	screen.disable_3d = true
	screen.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(screen)
	var display := Display.new()
	display.size = screen.size
	screen.add_child(display)
	return display

# При открытой карте оставляем данные полёта на соседнем экране.
func toggle_panel_map() -> void:
	flight_display.toggle_page()
	if flight_display.map_open:
		if right_display == null:
			right_display = _make_display()
			_panel_finish.set_shader_parameter("right_flight", right_display.get_parent().get_texture())
		right_display.reset_page()
	_panel_finish.set_shader_parameter("show_right", flight_display.map_open)

func toggle_knee() -> void:
	if knee == null:
		knee_map = _make_display()
		knee_map.toggle_page()
		knee = MeshInstance3D.new()
		var page := QuadMesh.new()
		page.size = Vector2(0.20, 0.15)
		var paper := StandardMaterial3D.new()
		paper.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		paper.albedo_texture = knee_map.get_parent().get_texture()
		page.material = paper
		knee.mesh = page
		knee.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		knee.position = Vector3(-0.233, 0.045, -3.546)
		knee.rotation = Vector3(-1.23, 0.68, 0)
		var frame := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.216, 0.166, 0.012)
		var trim := StandardMaterial3D.new()
		trim.albedo_color = Color("34383c")
		box.material = trim
		frame.mesh = box
		frame.position.z = -0.007
		frame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		knee.add_child(frame)
		add_child(knee)
	else:
		knee.visible = not knee.visible
	if knee.visible:
		knee_map.set_map_state(flight_display.zoom_index, flight_display._chart)
		if flight_display.map_open:
			toggle_panel_map()
	else:
		flight_display.set_map_state(knee_map.zoom_index, knee_map._chart)

func build() -> bool:
	var res = null
	for p in MODELS:
		if ResourceLoader.exists(p):
			res = load(p)
			break
	if res == null:
		push_warning("Не нашёл Mi-35M.obj, проверь пути в MODELS (cockpit.gd)")
		return false
	var root: Node3D
	if res is Mesh:
		root = MeshInstance3D.new()
		(root as MeshInstance3D).mesh = res
	elif res is PackedScene:
		root = (res as PackedScene).instantiate() as Node3D
	else:
		return false
	# исходная модель смотрит носом в +Z: разворачиваем на 180° и ставим колёса на -GEAR
	root.transform = Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, -GEAR - WHEEL_BOTTOM, 0.0))
	add_child(root)
	_fix(root)
	preload("res://assets/mi-35m/bezels.gd").attach(root)
	_build_gun(root)
	_build_optic(root)
	_build_rotors(root)
	return true

# Турель (рыскание) и пушка (тангаж) отдельными мешами: иерархия узлов повторяет кинематику.
func _build_gun(root: Node3D) -> void:
	var tmesh = load(TURRET_MODEL) if ResourceLoader.exists(TURRET_MODEL) else null
	var gmesh = load(GUN_MODEL) if ResourceLoader.exists(GUN_MODEL) else null
	if tmesh == null or gmesh == null:
		push_warning("Не нашёл turret.obj/gun.obj, турель не будет вращаться (cockpit.gd)")
		return
	turret_node = Node3D.new()
	turret_node.position = TURRET_PIVOT
	root.add_child(turret_node)
	var tmi := MeshInstance3D.new()
	tmi.mesh = tmesh
	turret_node.add_child(tmi)
	_fix(tmi)
	gun_node = Node3D.new()
	gun_node.position = GUN_PIVOT - TURRET_PIVOT
	turret_node.add_child(gun_node)
	var gmi := MeshInstance3D.new()
	gmi.mesh = gmesh
	gun_node.add_child(gmi)
	_fix(gmi)
	# вспышки — дети gun_node: живут в локальных осях пушки, двигаются вместе с ней без запаздывания
	flash_mesh = SphereMesh.new()
	flash_mesh.radius = 0.09
	flash_mesh.height = 0.18
	flash_mesh.radial_segments = 8
	flash_mesh.rings = 4
	flash_mat = StandardMaterial3D.new()
	flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flash_mat.albedo_color = Color(1.0, 0.82, 0.45, 0.95)
	flash_mesh.material = flash_mat
	for m in [MUZZLE_R, MUZZLE_L]:
		var f := MeshInstance3D.new()
		f.mesh = flash_mesh
		f.position = m
		f.visible = false
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.78, 0.42)
		l.light_energy = 2.5
		l.omni_range = 1.3              # подсвет ствола у дула: до кабины стрелка (~1.4 м) не достаёт
		var sl := SpotLight3D.new()
		sl.light_color = l.light_color
		sl.light_energy = 2.5
		sl.spot_range = 7.0
		sl.spot_angle = 60.0
		sl.rotation.y = PI              # вперёд по стволу: подсвечивает нос/подбородок спереди, кабина стрелка позади конуса
		f.add_child(sl)
		f.add_child(l)
		gun_node.add_child(f)
		gun_flash.append(f)
	set_gun_pose(gun_yaw, gun_pitch)

# Физическая камера стрелка: основание (своя ось рысканья) и головка (рысканье + тангаж),
# обе вращаются вокруг собственных центров, как настоящий прицел.
func _build_optic(root: Node3D) -> void:
	var bmesh = load(OPTIC_TURRET_MODEL) if ResourceLoader.exists(OPTIC_TURRET_MODEL) else null
	var cmesh = load(OPTIC_GUN_MODEL) if ResourceLoader.exists(OPTIC_GUN_MODEL) else null
	if bmesh == null or cmesh == null:
		push_warning("Не нашёл optic_turret.obj/optic_gun.obj, прицел стрелка не вращается (cockpit.gd)")
		return
	optic_node = Node3D.new()
	optic_node.position = OPTIC_TURRET_PIVOT
	root.add_child(optic_node)
	var bmi := MeshInstance3D.new()
	bmi.mesh = bmesh
	optic_node.add_child(bmi)
	_fix(bmi)
	optic_base_mesh = bmi
	optic_cam_node = Node3D.new()
	optic_cam_node.position = OPTIC_GUN_PIVOT
	root.add_child(optic_cam_node)
	optic_pitch_node = Node3D.new()
	optic_cam_node.add_child(optic_pitch_node)
	var cmi := MeshInstance3D.new()
	cmi.mesh = cmesh
	optic_pitch_node.add_child(cmi)
	_fix(cmi)
	optic_head_mesh = cmi
	set_gun_pose(gun_yaw, gun_pitch)

# Винты: лопасти вырезаны из Mi-35M.obj в отдельные mesh'и (tools/split_rotors.py) и
# собраны на узлах-пивотах — детях root (тот же разворот на 180° и посадка на колёса).
func _build_rotors(root: Node3D) -> void:
	var mmesh = load(ROTOR_MAIN_MODEL) if ResourceLoader.exists(ROTOR_MAIN_MODEL) else null
	var tmesh = load(ROTOR_TAIL_MODEL) if ResourceLoader.exists(ROTOR_TAIL_MODEL) else null
	if mmesh == null or tmesh == null:
		push_warning("Не нашёл rotor_main.obj/rotor_tail.obj, винты не будут вращаться (cockpit.gd)")
		return
	rotor_main_node = Node3D.new()
	rotor_main_node.position = ROTOR_MAIN_PIVOT
	root.add_child(rotor_main_node)
	var mmi := MeshInstance3D.new()
	mmi.mesh = mmesh
	rotor_main_node.add_child(mmi)
	_fix(mmi)
	rotor_main_blades = mmi
	rotor_tail_node = Node3D.new()
	rotor_tail_node.position = ROTOR_TAIL_PIVOT
	root.add_child(rotor_tail_node)
	var tmi := MeshInstance3D.new()
	tmi.mesh = tmesh
	rotor_tail_node.add_child(tmi)
	_fix(tmi)
	rotor_tail_blades = tmi

# Скорость вращения синхронизирована с тягой (col — общий шаг из снапшота, одинаков у всех клиентов).
func update_rotors(col: float, crashed: bool, d: float) -> void:
	if rotor_main_node == null or rotor_tail_node == null:
		return
	var target := 0.0 if crashed else ROTOR_IDLE + (ROTOR_MAIN_SPIN - ROTOR_IDLE) * clampf(col, 0.0, 1.0)
	rotor_speed = lerpf(rotor_speed, target, minf(1.0, ROTOR_SPINUP * d))
	rotor_angle = fmod(rotor_angle + rotor_speed * d, TAU)
	rotor_main_node.rotation.y = rotor_angle
	rotor_tail_node.rotation.x = rotor_angle * ROTOR_TAIL_RATIO
	# Motion blur: лопасти с ростом скорости постепенно растворяются в полупрозрачность —
	# их собственное быстрое вращение и даёт размытие, без статичного диска-тумана
	var b := clampf((rotor_speed - ROTOR_BLUR_SPEED) / (ROTOR_BLUR_FULL - ROTOR_BLUR_SPEED), 0.0, 1.0)
	rotor_main_blades.transparency = b * ROTOR_FADE
	rotor_tail_blades.transparency = b * ROTOR_FADE

# yaw/pitch — те же величины, что в weapons.gd (yaw + влево, pitch + вверх)
func set_gun_pose(yaw: float, pitch: float) -> void:
	gun_yaw = yaw
	gun_pitch = pitch
	if turret_node != null:
		turret_node.rotation.y = yaw
		gun_node.rotation.x = -pitch
	if optic_node != null:
		optic_node.rotation.y = yaw
		optic_cam_node.rotation.y = yaw
		optic_pitch_node.rotation.x = -pitch

# В режиме камеры стрелка саму модель прицела прячем — иначе головка попадает в кадр
func set_optic_visible(v: bool) -> void:
	if optic_base_mesh != null:
		optic_base_mesh.visible = v
	if optic_head_mesh != null:
		optic_head_mesh.visible = v

# Положение дула в осях корпуса вертолёта (как GUN_MOUNT в weapons.gd)
func gun_muzzle_body(right: bool) -> Vector3:
	var m: Vector3 = MUZZLE_R if right else MUZZLE_L
	m = Basis(Vector3.RIGHT, -gun_pitch) * m
	m += GUN_PIVOT - TURRET_PIVOT
	m = Basis(Vector3.UP, gun_yaw) * m
	return Basis(Vector3.UP, PI) * (TURRET_PIVOT + m) + Vector3(0.0, -GEAR - WHEEL_BOTTOM, 0.0)

# Позиция «глаза» физической камеры стрелка в осях корпуса: центр линзы головки.
# Головка крутится на своём центре (рыскание + тангаж), поэтому глаз, как глаз в голове,
# не только поворачивается, но и физически перемещается вместе с ней;
# тонкая подстройка — gunner_eye_off в main.gd (меню F1)
func optic_cam_body() -> Vector3:
	var m: Vector3 = Basis(Vector3.UP, gun_yaw) * (Basis(Vector3.RIGHT, -gun_pitch) * OPTIC_EYE)
	return Basis(Vector3.UP, PI) * (OPTIC_GUN_PIVOT + m) + Vector3(0.0, -GEAR - WHEEL_BOTTOM, 0.0)

# Вспышка в дуле: узлы заранее висят на пушке в локальных осях, на выстрел только включаются
func flash_muzzle(right: bool) -> void:
	if gun_flash.is_empty():
		return
	var f: Node3D = gun_flash[0 if right else 1]
	f.visible = true
	get_tree().create_timer(FLASH_LIFE).timeout.connect(_hide_flash.bind(f))

func _hide_flash(f: Node3D) -> void:
	if is_instance_valid(f):
		f.visible = false

# Отделка Б поверх исходной панели. Сохраняем исходный материал под ней.
const PANEL_MATERIAL := "0a05f3ad-f33f-4072-98cb-433330467059"
const PANEL_SHADER := "res://assets/mi-35m/front_panel.gdshader"
const DOOR_SHADER := "res://assets/mi-35m/door.gdshader"
const PANEL_FINISH := "res://assets/mi-35m/front_panel.svg"

# У 14 деталей одинаковый материал. Ищем единственную поверхность
# с геометрией исходной панели, даже если при импорте изменился порядок.
func _panel_surface(mesh: Mesh) -> int:
	return _cabin_surface(mesh, 38063, 44229)

func _cabin_surface(mesh: Mesh, vertices: int, indices: int) -> int:
	if not mesh is ArrayMesh:
		return -1
	var match_index := -1
	for i in mesh.get_surface_count():
		var mat := mesh.surface_get_material(i)
		if mat == null or mat.resource_name != PANEL_MATERIAL:
			continue
		if mesh.surface_get_array_len(i) != vertices or mesh.surface_get_array_index_len(i) != indices:
			continue
		if match_index != -1:
			return -1
		match_index = i
	return match_index

func _fix(n: Node) -> void:
	if n is MeshInstance3D and n.mesh != null:
		var panel := _panel_surface(n.mesh)
		var use_finish := panel >= 0 and Scenery.enabled("panel")
		var door := _cabin_surface(n.mesh, 3485, 3525) if use_finish else -1
		for i in n.mesh.get_surface_count():
			if i == door:
				var lining := ShaderMaterial.new()
				lining.shader = load(DOOR_SHADER)
				n.set_surface_override_material(i, lining)
				continue
			var src: Material = n.mesh.surface_get_material(i)
			var m: StandardMaterial3D
			if src is StandardMaterial3D:
				m = src.duplicate()
			else:
				m = StandardMaterial3D.new()
				m.albedo_color = Color(0.35, 0.38, 0.3)
			m.cull_mode = BaseMaterial3D.CULL_DISABLED      # тонкие оболочки: видны с обеих сторон
			n.set_surface_override_material(i, m)
			if src != null and src.resource_name == GLASS:
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				m.albedo_texture = null
				m.albedo_color = Color(0.72, 0.86, 0.95, 0.13)
				m.roughness = 0.05
			if use_finish and src != null and src.resource_name == "vibe_black":
				# Вставка слева над лобовым стеклом в исходной модели почти чёрная.
				m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				m.albedo_color = Color("1b1a19")
			if use_finish and i == panel:
				var finish := ShaderMaterial.new()
				finish.shader = load(PANEL_SHADER)
				finish.set_shader_parameter("finish", load(PANEL_FINISH))
				var cfg := ConfigFile.new()
				cfg.load(Scenery.PATH)
				var saved_display = cfg.get_value("scenery", "flight_display", false)
				if OS.get_cmdline_user_args().has("--flight-display") or (saved_display is bool and saved_display):
					_panel_finish = finish
					flight_display = _make_display()
					finish.set_shader_parameter("flight", flight_display.get_parent().get_texture())
					finish.set_shader_parameter("show_flight", true)
				m.next_pass = finish
	for c in n.get_children():
		_fix(c)
