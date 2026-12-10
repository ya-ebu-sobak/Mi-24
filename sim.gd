extends Node
# Авторитетная симуляция: полёт, оружие, цели. Ничего не знает про камеру,
# HUD, звук и устройства ввода — шаг задаётся словарём действий из roles.gd
# через net.step(). В мультиплеере этот файл крутится только на хосте;
# клиенты получают состояние через снапшоты (см. net.gd).

const Heli = preload("res://heli.gd")
const Weapons = preload("res://weapons.gd")
const Targets = preload("res://targets.gd")
const Terrain = preload("res://terrain.gd")
const Opfor = preload("res://opfor.gd")
const Roles = preload("res://roles.gd")

# Команда «управления нет» (шаг/тяга держатся на месте) — для случая, когда
# пилотскую роль выполняет другой игрок.
const NEUTRAL_CMD := {"pit": 0.0, "rol": 0.0, "yaw": 0.0, "col_abs": -1.0, "dcol": 0.0, "snappy": false}

var heli
var weapons
var targets
var opfor
var kills := [0, 0]             # счёт сбитого по ролям: [пилот, стрелок]
var kill_log: Array = []        # журнал уничтоженных вертолётом: {kind, killer, t}

func _init() -> void:
	heli = Heli.new()
	weapons = Weapons.new()
	weapons.heli = heli
	add_child(weapons)
	heli.reset_done.connect(weapons.reload)
	targets = Targets.new()
	add_child(targets)
	weapons.targets = targets
	targets.heli = heli
	targets.destroyed.connect(_on_target_destroyed)
	opfor = Opfor.new()
	opfor.heli = heli
	opfor.targets = targets
	opfor.weapons = weapons
	add_child(opfor)
	targets.heli = heli

func spawn(world_seed: int) -> void:
	targets.spawn(world_seed)

func _on_target_destroyed(id: int, killer: int) -> void:
	weapons._explode(targets.get_pos(id))
	# в счёт идут только сбитые юниты противника (союзники — зеркальные, но не цель)
	if killer >= 0 and killer < kills.size() and targets.is_foe(id):
		kills[killer] += 1
		# киллфид: только убийства игроками (пилот/стрелок), гаснет со временем (hud.gd)
		kill_log.append({"kind": targets.kind_of(id), "killer": killer, "t": targets.clock})
		if kill_log.size() > 40:
			kill_log.pop_front()

func step(dt: float, a: Dictionary) -> void:
	var aim: Vector2 = a["aim"]
	if aim != Vector2.ZERO:
		if a.get("aim_abs", false):
			# абсолютные углы от стрелка (по сети, с prediction у клиента) — выставляем напрямую
			weapons.set_gun_aim_abs(aim.x, aim.y)
		else:
			weapons.aim_gun(aim.x, aim.y)
	# тип снаряда пушки: выбор стрелка (merge), в соло — свой; применяем до weapons.step
	weapons.shell_type = int(a.get("shell", weapons.shell_type))
	# кто нажал гашетку: на хосте merge подставляет rocket_by/cannon_by, иначе — текущее место
	var seat: int = a.get("seat", 0)
	weapons.step(dt, a["rocket"], a["cannon"], a.get("rocket_by", seat), a.get("cannon_by", seat))
	opfor.step(dt)   # огонь врагов — только на авторитете; клиент получает визуал по событиям net.gd
	# ремонт: стоит на площадке у базы или на авиабазе подскока — узлы восстанавливаются
	if heli.agl() < 3.0 and heli.vel.length() < 2.0 \
			and Terrain.near_pad(heli.pos.x, heli.pos.z, 120.0):
		heli.dmg.repair(dt)
	if heli.is_crashed:
		if a["reset_pad"]:
			heli.reset()
		return
	heli.step(dt, a["pilot"] if a["pilot_active"] else NEUTRAL_CMD)

func reset() -> void:
	heli.reset()

func respawn() -> void:
	targets.respawn()
	opfor.cd.clear()
	opfor.sight.clear()
	opfor.zeroing.clear()
	kills = [0, 0]
	kill_log.clear()
