extends RefCounted

# Публичный кадр арены. Только хост ведёт время и меняет счёт.
const Flight = preload("res://arena/flight.gd")
const Link = preload("res://arena/link.gd")
const VERSION := 1
const HEADER := 24
const ROW := 84
const RADIUS := Flight.FIELD + Flight.MAX_SPEED * Flight.STEP + 0.01

var countdown := 0.0
var shown_time := 0.0
var paused := false

func send(link: Link, game: Flight, seconds := 0.0, frozen := false, final := false) -> Error:
	if link.mode != Link.Mode.HOST or not link.connected:
		return ERR_UNAVAILABLE
	var mask := roster(link.settings)
	if not _matches(game, link.settings, mask) or (final and not game.stopped):
		return ERR_INVALID_PARAMETER
	var data := PackedByteArray()
	data.resize(HEADER + ROW * game.active.size())
	data[0] = VERSION
	data[1] = int(frozen) | (int(game.stopped) << 1) | (int(game.guest) << 2)
	data[2] = mask
	data[3] = game.active.size()
	data.encode_float(4, seconds)
	data.encode_double(8, game.elapsed)
	data.encode_s32(16, game.scores[0])
	data.encode_s32(20, game.scores[1])
	var offset := HEADER
	for slot in game.active:
		var r := game.players[slot]
		data[offset] = slot
		data[offset + 1] = int(r.boost) | (int(r.resting) << 1) | (int(r.turning_back) << 2)
		if r.hearts < 0 or r.hearts > Flight.HEARTS:
			return ERR_INVALID_PARAMETER
		data[offset + 2] = r.hearts
		data[offset + 3] = 0
		data.encode_float(offset + 4, r.position.x)
		data.encode_float(offset + 8, r.position.y)
		data.encode_float(offset + 12, r.position.z)
		data.encode_float(offset + 16, r.heading)
		data.encode_float(offset + 20, r.pitch)
		data.encode_float(offset + 24, r.bank)
		data.encode_float(offset + 28, r.speed)
		data.encode_float(offset + 32, r.energy)
		data.encode_float(offset + 36, r.restart)
		data.encode_float(offset + 40, r.recover)
		data.encode_float(offset + 44, r.cooldown)
		data.encode_float(offset + 48, r.pulse)
		data.encode_float(offset + 52, r.hit)
		var counters := [r.returns, r.points, r.losses, r.pulses, r.touches, r.streak, r.best]
		for j in counters.size():
			if counters[j] < 0 or counters[j] > 0x7fffffff:
				return ERR_INVALID_PARAMETER
			data.encode_s32(offset + 56 + j * 4, counters[j])
		offset += ROW
	if not _valid(data, mask):
		return ERR_INVALID_PARAMETER
	return link.send_frame(data, final)

# Состав участников и правила приходят отдельно по надёжному каналу.
static func roster(rules: Dictionary) -> int:
	var size: Variant = rules.get("size", 1)
	var rivals: Variant = rules.get("rivals", size)
	if not size is int or not rivals is int or size < 1 or size > 4 or rivals < 1 or rivals > 4:
		return 0
	if not rules.get("round_seed", 73) is int or not rules.get("invulnerable", false) is bool:
		return 0
	if not rules.get("fast", false) is bool or not rules.get("spectator", false) is bool:
		return 0
	for key in ["blue", "amber"]:
		var style: Variant = rules.get(key, 0)
		if not style is int or style < 0 or style > 3:
			return 0
	return ((1 << size) - 1) | (((1 << rivals) - 1) << 4)

static func _matches(game: Flight, rules: Dictionary, mask: int) -> bool:
	if not mask or game.players.size() != 8 or game.scores.size() != 2:
		return false
	if game.fast != rules.get("fast", false) or game.spectator != rules.get("spectator", false):
		return false
	if game.invulnerable != rules.get("invulnerable", false):
		return false
	var last := -1
	for slot in game.active:
		if slot <= last or slot > 7 or (mask & (1 << slot)) == 0:
			return false
		last = slot
		mask ^= 1 << slot
	return mask == 0

static func _position(data: PackedByteArray, i: int) -> Vector3:
	return Vector3(data.decode_float(i + 4), data.decode_float(i + 8), data.decode_float(i + 12))

# Проверяем весь кадр до записи в игру, в том числе последнюю строку.
static func _valid(data: PackedByteArray, mask: int) -> bool:
	if not mask or data.size() < HEADER or data[0] != VERSION or data[1] > 7 or data[2] != mask:
		return false
	if data.size() != HEADER + ROW * data[3]:
		return false
	var seconds := data.decode_float(4)
	var elapsed := data.decode_double(8)
	if not is_finite(seconds) or seconds < 0.0 or seconds > 60.0 or not is_finite(elapsed) or elapsed < 0.0:
		return false
	if data.decode_s32(16) < 0 or data.decode_s32(20) < 0:
		return false
	var i := HEADER
	for slot in 8:
		if (mask & (1 << slot)) == 0:
			continue
		if i >= data.size() or data[i] != slot or data[i + 1] > 7:
			return false
		if data[i + 2] > Flight.HEARTS or data[i + 3] != 0:
			return false
		var pos := _position(data, i)
		if not pos.is_finite() or pos.y < Flight.MIN_ALT or pos.y > Flight.MAX_ALT:
			return false
		if pos.x * pos.x + pos.z * pos.z > RADIUS * RADIUS:
			return false
		# Небольшой запас нужен при округлении до float32.
		const MAXIMA := [PI + 0.0001, PI / 2, PI, Flight.MAX_SPEED, 1.0,
				Flight.RESET_TIME, 1.5, Flight.REST + 0.0001, Flight.FLASH + 0.0001, 0.331]
		for j in MAXIMA.size():
			var value := data.decode_float(i + 16 + j * 4)
			if not is_finite(value) or value > MAXIMA[j] or value < (-MAXIMA[j] if j < 3 else 0.0):
				return false
		for j in 7:
			if data.decode_s32(i + 56 + j * 4) < 0:
				return false
		i += ROW
	return i == data.size()

# При паузе, обратном отсчёте и возвращении сразу показываем новое состояние.
func apply(link: Link, game: Flight, smooth := true) -> bool:
	if link.mode != Link.Mode.GUEST or not link.connected or link.latest_us <= 0:
		paused = false
		countdown = 0.0
		return false
	var data := link.latest
	var mask := roster(link.settings)
	if not _valid(data, mask) or (link.result_received and (data[1] & 2) == 0):
		return false
	if not _matches(game, link.settings, mask):
		game.reset(link.settings)
	paused = (data[1] & 1) != 0
	game.stopped = (data[1] & 2) != 0
	game.guest = (data[1] & 4) != 0
	countdown = data.decode_float(4)
	game.elapsed = data.decode_double(8)
	game.scores[0] = data.decode_s32(16)
	game.scores[1] = data.decode_s32(20)
	var prev := link.previous
	var t := link.weight() if smooth else 1.0
	var blend := t < 1.0 and not paused and not game.stopped and countdown == 0.0 \
			and _valid(prev, mask) and prev[1] == data[1] and prev.decode_float(4) == 0.0 \
			and prev.decode_double(8) < game.elapsed
	shown_time = lerpf(prev.decode_double(8), game.elapsed, t) if blend else game.elapsed
	var i := HEADER
	for slot in game.active:
		var r := game.players[slot]
		r.boost = (data[i + 1] & 1) != 0
		r.resting = (data[i + 1] & 2) != 0
		r.turning_back = (data[i + 1] & 4) != 0
		r.hearts = data[i + 2]
		r.position = _position(data, i)
		r.heading = data.decode_float(i + 16)
		r.pitch = data.decode_float(i + 20)
		r.bank = data.decode_float(i + 24)
		r.speed = data.decode_float(i + 28)
		r.energy = data.decode_float(i + 32)
		r.restart = data.decode_float(i + 36)
		r.recover = data.decode_float(i + 40)
		r.cooldown = data.decode_float(i + 44)
		r.pulse = data.decode_float(i + 48)
		r.hit = data.decode_float(i + 52)
		r.returns = data.decode_s32(i + 56)
		r.points = data.decode_s32(i + 60)
		r.losses = data.decode_s32(i + 64)
		r.pulses = data.decode_s32(i + 68)
		r.touches = data.decode_s32(i + 72)
		r.streak = data.decode_s32(i + 76)
		r.best = data.decode_s32(i + 80)
		if blend and r.restart == 0.0 and prev.decode_float(i + 36) == 0.0 \
				and prev.decode_s32(i + 56) == r.returns:
			r.position = _position(prev, i).lerp(r.position, t)
			r.heading = lerp_angle(prev.decode_float(i + 16), r.heading, t)
			r.pitch = lerpf(prev.decode_float(i + 20), r.pitch, t)
			r.bank = lerpf(prev.decode_float(i + 24), r.bank, t)
			r.speed = lerpf(prev.decode_float(i + 28), r.speed, t)
			r.energy = lerpf(prev.decode_float(i + 32), r.energy, t)
			# Новый импульс показываем сразу. Радиус и шкалы плавно меняются между кадрами.
			if r.pulses == prev.decode_s32(i + 68):
				r.cooldown = lerpf(prev.decode_float(i + 44), r.cooldown, t)
				r.pulse = lerpf(prev.decode_float(i + 48), r.pulse, t)
		i += ROW
	return true
