extends RefCounted

# Бесконечная арена с условными импульсами. Слот 0 принадлежит ведущему, 4 — гостю.
# У игрока и бота общие правила движения и перезарядки.
const FIELD := 1050.0
const TURN_LINE := 830.0
const INPUT_WINDOW := 0.13
const MIN_ALT := 110.0
const MAX_ALT := 410.0
const STEP := 1.0 / 120.0
const ROUND_OFF := 1e-10
const MAX_SPEED := 135.0
const CRUISE := 89.0
const SLOW := 46.0
const RESET_TIME := 2.5
const HEARTS := 3
const REST := 1.65
const FLASH := 0.76
const SIZE := 142.0
const SPARE := 0.78

class Runner:
	var position := Vector3.ZERO
	var heading := 0.0
	var pitch := 0.0
	var bank := 0.0
	var speed := CRUISE
	var energy := 1.0
	var boost := false
	var resting := false
	var restart := 0.0
	var returns := 0
	var goal := Vector3.ZERO
	var passes := 0
	var routine := RandomNumberGenerator.new()
	var hearts := HEARTS
	var recover := 0.0
	var cooldown := 0.0
	var pulse := 0.0
	var painted := 0
	var points := 0
	var losses := 0
	var pulses := 0
	var touches := 0
	var streak := 0
	var best := 0
	var hit := 0.0
	var automatic := 0.0
	var turning_back := false
	var buffered := 0.0

	func forward() -> Vector3:
		return Vector3(sin(heading) * cos(pitch), sin(pitch), -cos(heading) * cos(pitch))

	func radius() -> float:
		return SIZE * (1.0 - pow(clampf(pulse / FLASH, 0.0, 1.0), 2.0))

var spectator := false
var fast := false
var invulnerable := false
var guest := false:
	set(value):
		if guest != value:
			guest_steer = Vector2.ZERO
			guest_boost = false
			guest_brake = false
			guest_action = false
			if not players.is_empty():
				players[4].buffered = 0.0
		guest = value
var guest_steer := Vector2.ZERO
var guest_boost := false
var guest_brake := false
var guest_action := false
var players: Array[Runner] = []
var active := PackedInt32Array()
var scores := PackedInt32Array([0, 0])
var elapsed := 0.0
var stopped := true
var _remainder := 0.0
var _steps := 0
var _contacts := PackedInt32Array()

func reset(options: Dictionary) -> void:
	var count := clampi(int(options.get("size", 1)), 1, 4)
	var rivals := clampi(int(options.get("rivals", count)), 1, 4)
	spectator = options.get("spectator", false)
	fast = options.get("fast", false)
	invulnerable = options.get("invulnerable", false)
	guest = false
	guest_steer = Vector2.ZERO
	guest_boost = false
	guest_brake = false
	guest_action = false
	_remainder = 0.0
	_steps = 0
	elapsed = 0.0
	stopped = false
	scores.fill(0)
	active.clear()
	_contacts.resize(8)
	players.clear()
	for slot in 8:
		players.append(Runner.new())
		if slot % 4 < (count if slot < 4 else rivals):
			active.append(slot)
			players[slot].routine.seed = int(options.get("round_seed", 73)) * 997 + slot * 263
			_place(slot)

func _place(slot: int) -> void:
	var r := players[slot]
	var side := 1 if slot < 4 else -1
	var pos := slot % 4
	r.position = Vector3([0, -125, 125, -220][pos] * side, [226, 202, 253, 280][pos],
			[689, 736, 736, 697][pos] * side)
	r.pitch = 0.0
	r.bank = 0.0
	r.heading = 0.0 if side > 0 else PI
	r.speed = CRUISE
	r.energy = 1.0
	r.resting = false
	r.boost = false
	r.restart = 0.0
	r.turning_back = false
	r.buffered = 0.0
	r.hearts = HEARTS
	r.recover = 1.5
	r.cooldown = 0.0
	r.pulse = 0.0
	r.hit = 0.0
	r.painted = 0
	r.automatic = r.routine.randf_range(0.1, 1.7)
	r.passes = 0
	_next(r)

func is_player(slot: int) -> bool:
	return (slot == 0 and not spectator) or (slot == 4 and guest)

func advance(seconds: float, steer := Vector2.ZERO, boost := false, brake := false, action := false) -> void:
	if not is_finite(seconds) or seconds <= 0.0 or stopped:
		return
	_remainder += seconds
	if action and not spectator:
		players[0].buffered = INPUT_WINDOW
	if guest_action and guest:
		players[4].buffered = INPUT_WINDOW
	var control := steer.clamp(Vector2(-1, -1), Vector2.ONE) if steer.is_finite() else Vector2.ZERO
	# Вычитаем целые шаги одним действием, чтобы при длинном прогоне не терять такт.
	var ticks := floori((_remainder + ROUND_OFF) / STEP)
	_remainder -= ticks * STEP
	for tick in ticks:
		_steps += 1
		for slot in active:
			var r := players[slot]
			if r.restart > 0.0:
				r.restart = _countdown(r.restart)
				if r.restart <= 0.0:
					_place(slot)
				continue
			r.cooldown = _countdown(r.cooldown)
			r.pulse = _countdown(r.pulse)
			r.recover = _countdown(r.recover)
			r.hit = _countdown(r.hit)
			if slot == 0 and not spectator:
				_move(r, control, boost, brake)
				_press(r, action)
			elif slot == 4 and guest:
				_move(r, guest_steer.clamp(-Vector2.ONE, Vector2.ONE) if guest_steer.is_finite() else Vector2.ZERO, guest_boost, guest_brake)
				_press(r, guest_action)
			else:
				_auto(r)
			if r.position.x * r.position.x + r.position.z * r.position.z > FIELD * FIELD:
				_leave(r)
		_overlap()
	elapsed = _steps * STEP

# Остаток округления на границе шага не продлевает паузу на целый такт.
static func _countdown(value: float) -> float:
	return 0.0 if value <= STEP + ROUND_OFF else value - STEP

# Короткое нажатие между шагами или перед восстановлением импульса не теряется.
func _press(r: Runner, held: bool) -> void:
	if held:
		r.buffered = INPUT_WINDOW
	if r.buffered > 0.0:
		if r.cooldown <= 0.0:
			_paint(r)
			r.buffered = 0.0
		else:
			r.buffered = _countdown(r.buffered)

func _paint(r: Runner) -> void:
	if r.cooldown > 0.0:
		return
	r.pulse = FLASH
	r.cooldown = REST
	r.painted = 0
	r.pulses += 1

# Эффект одного касания за вспышку. Сначала отмечаем все пересечения,
# потом меняем счёт. Два участника могут получить очко в один и тот же шаг.
func _overlap() -> void:
	_contacts.fill(-1)
	for j in active:
		var other := players[j]
		if other.restart > 0.0 or other.recover > 0.0 or (invulnerable and is_player(j)):
			continue
		var best := INF
		for i in active:
			if (i < 4) == (j < 4):
				continue
			var r := players[i]
			if r.pulse <= 0.0 or (r.painted & (1 << j)) != 0:
				continue
			var d := r.position.distance_squared_to(other.position)
			var radius := r.radius()
			if d < radius * radius and d < best:
				best = d
				_contacts[j] = i
	for j in active:
		var i := _contacts[j]
		if i < 0:
			continue
		var r := players[i]
		var other := players[j]
		r.painted |= 1 << j
		r.touches += 1
		other.hearts -= 1
		other.hit = 0.33
		other.recover = SPARE
		if other.hearts == 0:
			scores[0 if i < 4 else 1] += 1
			r.points += 1
			r.streak += 1
			r.best = maxi(r.best, r.streak)
			other.losses += 1
	for j in active:
		if players[j].hearts == 0 and players[j].restart <= 0.0:
			_leave(players[j])

func _leave(r: Runner) -> void:
	r.returns += 1
	r.restart = RESET_TIME
	r.streak = 0
	r.boost = false
	r.pulse = 0.0

# Вверх и вниз меняют высоту. При отпускании выравниваем крен и тангаж.
func _move(r: Runner, steer: Vector2, sprint: bool, brake: bool) -> void:
	# У границы возвращаемся плавной дугой, с теми же ограничениями на поворот.
	var outward := Vector2(r.position.x, r.position.z)
	var forward := Vector2(sin(r.heading), -cos(r.heading))
	if not r.turning_back and outward.length_squared() > TURN_LINE * TURN_LINE and outward.dot(forward) > 0.0:
		r.turning_back = true
	if r.turning_back:
		var diff := angle_difference(r.heading, atan2(-outward.x, outward.y))
		# Передаём управление почти по направлению к центру. Иначе два
		# ровных полёта расходятся на всё большее расстояние с каждым кругом.
		if absf(diff) < 0.03:
			r.turning_back = false
		else:
			if absf(diff) > 2.95:
				diff = -PI if r.bank > 0.0 else PI
			steer.x = clampf(diff * 2.0, -1.0, 1.0)
			sprint = false
			brake = true
	if r.energy >= 0.33:
		r.resting = false
	r.boost = sprint and not brake and not r.resting
	r.energy = clampf(r.energy + (-0.31 if r.boost else 0.16) * STEP, 0.0, 1.0)
	if r.energy <= 0.0:
		r.resting = true
	var target := SLOW if brake else (MAX_SPEED if r.boost else CRUISE)
	r.speed = move_toward(r.speed, target, 54.0 * STEP)
	var turn := 1.58 - 0.48 * (r.speed / MAX_SPEED)
	r.bank = move_toward(r.bank, -steer.x * 0.96, STEP * 3.8)
	r.heading = wrapf(r.heading - turn * r.bank * STEP, -PI, PI)
	var vertical := steer.y * 0.67
	var margin := (MAX_ALT - r.position.y) if vertical > 0 else (r.position.y - MIN_ALT)
	vertical *= smoothstep(0.0, 50.0, margin)
	r.pitch = move_toward(r.pitch, vertical, STEP * 1.65)
	r.position += r.forward() * (r.speed * STEP)
	r.position.y = clampf(r.position.y, MIN_ALT, MAX_ALT)

# Спортивные петли с проходом через середину поля. Боты не читают
# чужой ввод и не получают сведения о других участниках.
func _next(r: Runner) -> void:
	var angle := r.routine.randf_range(-PI, PI)
	var span := r.routine.randf_range(228, 378) if r.passes % 2 != 0 else r.routine.randf_range(8, 61)
	var altitude := r.routine.randf_range(156, 329) if r.passes % 2 != 0 else r.routine.randf_range(209, 256)
	r.goal = Vector3(span * sin(angle), altitude, span * cos(angle))

func _auto(r: Runner) -> void:
	var offset := r.goal - r.position
	var along := Vector2(offset.x, offset.z)
	if along.length_squared() < 47.0 * 47.0:
		r.passes += 1
		_next(r)
		offset = r.goal - r.position
		along = Vector2(offset.x, offset.z)
	var yaw := angle_difference(r.heading, atan2(along.x, -along.y))
	var pitch := atan2(offset.y, maxf(45.0, along.length()))
	var turning := absf(yaw) > 0.74
	var sprint := fast and not turning and along.length_squared() > 301.0 * 301.0
	_move(r, Vector2(clampf(yaw * 1.84, -1, 1), clampf(pitch * 1.55, -1, 1)), sprint, turning)
	r.automatic -= STEP
	if r.automatic <= 0.0:
		_paint(r)
		r.automatic = REST + r.routine.randf_range(0.01, 0.38 if fast else 1.15)

func summary() -> Dictionary:
	var lines := []
	for i in active:
		var r := players[i]
		lines.append({"slot": i, "points": r.points, "losses": r.losses, "best": r.best,
				"pulses": r.pulses, "touches": r.touches, "returns": r.returns})
	return {"time": elapsed, "scores": Array(scores), "slots": lines}
