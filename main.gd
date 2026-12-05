extends Node3D
# Ми-24 от первого лица. Точка сборки: создаёт модули и роутит события ввода.
# Симуляция — sim.gd (шагается словарями действий), локальная картина — view.gd,
# ввод -> действия роли — roles.gd, транспорт коопа — net.gd, декорации — world.gd.
# Физика полёта живёт в heli.gd. Файл не должен обрастать логикой: новое — в модули.

const Roles = preload("res://roles.gd")
const Net = preload("res://net.gd")
const Sim = preload("res://sim.gd")
const World = preload("res://world.gd")
const View = preload("res://view.gd")

const WORLD_SEED := 12345                  # общий seed: у всех клиентов мир одинаковый

var sim
var world
var roles
var net
var view
var started := false               # игра стоит, пока на стартовом экране не выбран режим

func _ready() -> void:
	sim = Sim.new()
	add_child(sim)
	world = World.new()
	add_child(world)
	world.build(WORLD_SEED)
	sim.spawn(WORLD_SEED)
	roles = Roles.new()
	view = View.new()
	add_child(view)
	net = Net.new()
	add_child(net)
	view.net = net
	# меню HUD строится в setup() и читает game.net — net должен существовать раньше
	view.setup(sim, roles.ctl)
	# HUD подписывается на события вертолёта, а не наоборот
	sim.heli.crashed.connect(func(m: String): view.hud.crash_msg = m)
	sim.heli.reset_done.connect(func(): view.hud.crash_msg = "")
	net.state_changed.connect(func(): view.set_seat(net.role))
	net.crash_msg_changed.connect(func(m: String): view.hud.crash_msg = m)
	# мышь свободна, пока на стартовом экране не выбран режим
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

# Выбор режима со стартового экрана (hud.gd); режим хоста авторитетен в коопе — клиент не интегрирует heli
func start_mode(hard: bool) -> void:
	if started:
		return
	started = true
	sim.heli.set_hardcore(hard)
	view.hud.close_start()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

# Присоединение к кооп-игре со стартового экрана: локальный игрок — стрелок
func join_coop(ip: String, port: int) -> void:
	if started:
		return
	net.join_game(ip, port)
	started = true
	view.hud.close_start()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

# «Выйти в меню» из меню в игре: разорвать кооп и вернуться на стартовый экран
func to_menu() -> void:
	net.leave()
	started = false
	view.hud.crash_msg = ""
	view.hud.open_start()
	view.reset_view()
	sim.heli.reset()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

# ---------------------------------------------------------------- ввод

func _input(e: InputEvent) -> void:
	if view.hud.start_open:
		return
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not view.hud.menu_open:
		# у стрелка мышью водит пушку только при зажатой ПКМ (камера из пушки); в свободном обзоре — голова;
		# у пилота мышь по умолчанию управляет вертолётом (виртуальная ручка)
		if view.is_gun_sight():
			roles.add_gun_aim(e.relative, view.gun_sens())
		elif view.free_look:
			view.apply_look(e.relative)
		elif view.seat == Roles.Seat.PILOT:
			roles.add_pilot_stick(e.relative)
		else:
			view.apply_look(e.relative)
	elif e is InputEventMouseButton and e.pressed:
		view.handle_button(e)
	elif e is InputEventKey and e.pressed and not e.echo:
		# левый Alt — переключение свободного обзора (правый не трогаем: int(location) == 2)
		if e.keycode == KEY_ALT and int(e.location) != 2:
			view.toggle_free_look()
			get_viewport().set_input_as_handled()
		elif e.keycode == KEY_TAB and not view.hud.menu_open and net.is_solo():
			view.cycle_seat()
			get_viewport().set_input_as_handled()

func _unhandled_input(e: InputEvent) -> void:
	if view.hud.start_open:
		return
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_R and not net.is_client():
			# рестарт вертолёта: в соло и у пилота-хоста в коопе (клиенту состояние придёт со снапшотами)
			sim.reset()
		elif e.keycode == KEY_F1 or e.keycode == KEY_ESCAPE:
			view.hud.toggle_menu()
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if view.hud.menu_open else Input.MOUSE_MODE_CAPTURED
		elif e.keycode == KEY_C:
			view.reset_view()
		elif e.keycode == KEY_M:
			view.hud.toggle_map()
		elif e.keycode == KEY_N:
			view.toggle_fx()
		elif e.keycode == KEY_X:
			view.reset_head_stats()
		elif e.keycode == KEY_F4:
			view.hud.show_panel = not view.hud.show_panel
		elif e.keycode == KEY_F5 and net.is_solo():
			sim.respawn()

# ---------------------------------------------------------------- шаги

func _physics_process(dt: float) -> void:
	# в соло меню ставит игру на паузу; меню хоста в коопе паузит всех (снапшоты стоят,
	# клиент замирает); своё меню клиента игру не останавливает — гасится только его локальный ввод
	if not started or (view.hud.menu_open and not net.is_client()):
		return
	if view.cockpit:
		view.cockpit.set_gun_pose(sim.weapons.gun_yaw, sim.weapons.gun_pitch)   # до step: пуля летит из дула текущей наводки
	# стабилизатор прицела (T): компенсация части движений вертолёта, не идеальная
	roles.add_stab(view.stab_compensation(dt, view.is_gun_sight() and roles.stab_on and not sim.heli.is_crashed))
	var actions: Dictionary = roles.actions(dt, view.seat, net.is_solo())
	if view.hud.menu_open and net.is_client():
		# меню открыто: локальный игрок ничего не делает, но сеть и накат снапшотов живут
		actions["pilot_active"] = false
		actions["rocket"] = false
		actions["cannon"] = false
		actions["reset_pad"] = false
		actions["aim"] = Vector2.ZERO
	net.step(dt, actions, sim)

func _process(d: float) -> void:
	view.update(d)
