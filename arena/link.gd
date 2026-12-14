extends RefCounted

# Отдельный сеанс арены. Оба участника вызывают poll() даже поверх меню.
# Хост ведёт игру, гость отправляет только своё управление.
enum Mode { OFF, HOST, GUEST }
enum Packet { OPTIONS, READY, INPUT, FRAME, RESULT, RECEIPT }
const VERSION := 2
const LIMIT := 1024
const WAIT_MS := 10_000
const INPUT_MS := 350
const SAMPLE_GAP_US := 350_000

var mode := Mode.OFF
var local_slot := -1
var port := 0
var connected := false   # Настройки приняты и подтверждены.
var peer_present: bool:
	get:
		return _remote != 0
var settings := {}
var revision := 0

# На хосте. При потере управления сбрасываем и оси, и удерживаемые кнопки.
var has_input := false
var steer := Vector2.ZERO
var boost := false
var brake := false
var action := false
var tapped := false   # Нажали и отпустили за один опрос.

# На госте. Время проставляет хост. Содержимое кадра определяет сама игра.
var result_received := false
var receipt_received := false
var _result_sent := false
var previous := PackedByteArray()
var latest := PackedByteArray()
var previous_us := 0
var latest_us := 0
var _arrived_us := 0
var _sent_us := 0
var _input_ms := 0
var _peer: ENetMultiplayerPeer
var _remote := 0
var _pending_address := ""
var _deadline := 0
var _announce := false

func host(requested_port: int, options: Dictionary, bind_ip := "127.0.0.1") -> Error:
	if _peer:
		return ERR_ALREADY_IN_USE
	if requested_port < 0 or requested_port > 65535 or not bind_ip.is_valid_ip_address():
		return ERR_INVALID_PARAMETER
	var peer := ENetMultiplayerPeer.new()
	peer.set_bind_ip(bind_ip)
	# После отмены ENet может временно держать незавершённое соединение.
	# Оставляем место для повтора. К игре всё равно допускаем лишь одного гостя.
	var error := peer.create_server(requested_port, 2, 2)
	if error != OK:
		return error
	_bind(peer, Mode.HOST)
	port = peer.host.get_local_port()
	error = configure(options)
	if error != OK:
		close()
	return error

func join(address: String, remote_port: int) -> Error:
	if _peer:
		return ERR_ALREADY_IN_USE
	if not address.is_valid_ip_address() or remote_port < 1 or remote_port > 65535:
		return ERR_INVALID_PARAMETER
	# Отмена в том же кадре не должна занимать место на сервере.
	_bind(ENetMultiplayerPeer.new(), Mode.GUEST)
	_pending_address = address
	port = remote_port
	_deadline = Time.get_ticks_msec() + WAIT_MS
	return OK

func _bind(peer: ENetMultiplayerPeer, role: Mode) -> void:
	_peer = peer
	mode = role
	local_slot = 0 if mode == Mode.HOST else 4
	_peer.peer_connected.connect(_joined)
	_peer.peer_disconnected.connect(_left)

func _joined(id: int) -> void:
	if _remote != 0:
		_peer.disconnect_peer(id)
		return
	_remote = id
	if mode == Mode.HOST:
		_announce = true
		_deadline = Time.get_ticks_msec() + WAIT_MS

func _left(id: int) -> void:
	if id != _remote:
		return
	_remote = 0
	_deadline = 0
	_announce = false
	_reset_streams()

func close() -> void:
	if _peer and _pending_address.is_empty():
		# Обрабатываем уже пришедший ответ до разрыва незавершённого соединения.
		if mode == Mode.GUEST and _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTING:
			_peer.poll()
		_peer.close()
	_peer = null
	_pending_address = ""
	_left(_remote)
	mode = Mode.OFF
	local_slot = -1
	port = 0
	revision = 0
	settings = {}

func _reset_streams() -> void:
	connected = false
	result_received = false
	receipt_received = false
	_result_sent = false
	_clear_input()
	previous = PackedByteArray()
	latest = PackedByteArray()
	previous_us = 0
	latest_us = 0
	_arrived_us = 0
	_sent_us = 0

func _clear_input() -> void:
	has_input = false
	steer = Vector2.ZERO
	boost = false
	brake = false
	action = false
	tapped = false

# Настройки — плоский JSON. Сетевые данные не создают объекты игры.
static func _options(data: Variant) -> Dictionary:
	if not data is Dictionary or not data.get("invulnerable", false) is bool:
		return {}
	var result := {"invulnerable": false}
	for key in data:
		if not key is String or typeof(data[key]) not in [TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING]:
			return {}
		if data[key] is float and not is_finite(data[key]):
			return {}
		# JSON разбирает числа как float. Целые значения сохраняем без потери точности.
		if typeof(data[key]) in [TYPE_FLOAT, TYPE_INT] and absf(data[key]) > 9007199254740991.0:
			return {}
		result[key] = int(data[key]) if data[key] is float and data[key] == floorf(data[key]) else data[key]
	result.make_read_only()
	return result

func configure(options: Dictionary) -> Error:
	if mode != Mode.HOST:
		return ERR_UNAUTHORIZED
	var next := _options(options)
	if next.is_empty() or JSON.stringify(next, "", true, true).to_utf8_buffer().size() > LIMIT:
		return ERR_INVALID_PARAMETER
	if settings != next:
		settings = next
		revision += 1
		_reset_streams()
		if _remote:
			_announce = true
			_deadline = Time.get_ticks_msec() + WAIT_MS
	return OK

func poll() -> Error:
	tapped = false
	if not _peer:
		return OK
	if not _pending_address.is_empty():
		if Time.get_ticks_msec() >= _deadline:
			close()
			return ERR_TIMEOUT
		if _pending_address == "127.0.0.1":
			_peer.set_bind_ip(_pending_address)
		var opened := _peer.create_client(_pending_address, port, 2)
		if opened != OK:
			close()
			return opened
		_pending_address = ""
	_peer.poll()
	if mode == Mode.GUEST and _peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
		close()
		return ERR_CONNECTION_ERROR
	if _announce:
		var error := _send(Packet.OPTIONS, JSON.stringify(settings, "", true, true).to_utf8_buffer())
		if error != OK:
			return error
		_announce = false
	while _peer.get_available_packet_count() > 0:
		var sender := _peer.get_packet_peer()
		var data := _peer.get_packet()
		if sender == _remote:
			_read(data)
	var now := Time.get_ticks_msec()
	if _deadline and now >= _deadline:
		if mode == Mode.GUEST:
			close()
		else:
			_peer.disconnect_peer(_remote)
			_left(_remote)
		return ERR_TIMEOUT
	if has_input and now - _input_ms >= INPUT_MS:
		_clear_input()
	return OK

# Кнопки передаются как текущее состояние. В локальном меню посылаем нули.
func send_controls(turn: float, climb: float, sprint: bool, slow: bool, button: bool) -> Error:
	if mode != Mode.GUEST or not connected:
		return ERR_UNAVAILABLE
	if not is_finite(turn) or not is_finite(climb):
		return ERR_INVALID_PARAMETER
	var data := PackedByteArray()
	data.resize(9)
	data.encode_float(0, clampf(turn, -1.0, 1.0))
	data.encode_float(4, clampf(climb, -1.0, 1.0))
	data[8] = int(sprint) | (int(slow) << 1) | (int(button) << 2)
	return _send(Packet.INPUT, data)

func send_frame(data: PackedByteArray, final := false) -> Error:
	if mode != Mode.HOST or not connected or _result_sent:
		return ERR_UNAVAILABLE
	if data.is_empty() or data.size() > LIMIT:
		return ERR_INVALID_PARAMETER
	var error := _send(Packet.RESULT if final else Packet.FRAME, data)
	_result_sent = final and error == OK
	return error

# Гость подтверждает итоги после проверки и применения последнего кадра.
func confirm_result() -> Error:
	if mode != Mode.GUEST or not result_received:
		return ERR_UNAVAILABLE
	return _send(Packet.RECEIPT)

func _send(kind: Packet, data := PackedByteArray()) -> Error:
	var live := kind == Packet.INPUT or kind == Packet.FRAME
	var timed := live or kind == Packet.RESULT
	var packet := PackedByteArray()
	packet.resize(14 if timed else 6)
	packet[0] = VERSION
	packet[1] = kind
	packet.encode_u32(2, revision)
	if timed:
		_sent_us = maxi(_sent_us + 1, Time.get_ticks_usec())
		packet.encode_u64(6, _sent_us)
	packet.append_array(data)
	_peer.set_target_peer(_remote)
	_peer.transfer_channel = 1 if live else 0
	_peer.transfer_mode = (MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED if live
			else MultiplayerPeer.TRANSFER_MODE_RELIABLE)
	var error := _peer.put_packet(packet)
	if error == OK and (kind == Packet.RESULT or kind == Packet.RECEIPT):
		_peer.host.flush()
	return error

func _read(data: PackedByteArray) -> void:
	if data.size() < 6 or data.size() > LIMIT + 14 or data[0] != VERSION:
		return
	var kind := data[1]
	var rev := data.decode_u32(2)
	if mode == Mode.GUEST and kind == Packet.OPTIONS and rev > revision:
		var next := _options(JSON.parse_string(data.slice(6).get_string_from_utf8()))
		if not next.is_empty():
			_reset_streams()
			settings = next
			revision = rev
			connected = _send(Packet.READY) == OK
			if connected:
				_deadline = 0
		return
	if rev != revision:
		return
	if mode == Mode.HOST and kind == Packet.READY and data.size() == 6:
		connected = true
		_deadline = 0
		return
	if mode == Mode.HOST and kind == Packet.RECEIPT and _result_sent and data.size() == 6:
		receipt_received = true
		return
	if not connected or data.size() <= 14:
		return
	var stamp := data.decode_u64(6)
	if stamp <= latest_us:
		return
	if mode == Mode.HOST and kind == Packet.INPUT and data.size() == 23:
		var axes := Vector2(data.decode_float(14), data.decode_float(18))
		if not axes.is_finite():
			return
		steer = axes.clamp(-Vector2.ONE, Vector2.ONE)
		boost = (data[22] & 1) != 0
		brake = (data[22] & 2) != 0
		action = (data[22] & 4) != 0
		tapped = tapped or action
		latest_us = stamp
		_input_ms = Time.get_ticks_msec()
		has_input = true
	elif mode == Mode.GUEST and not result_received and kind in [Packet.FRAME, Packet.RESULT]:
		result_received = kind == Packet.RESULT
		var arrival := Time.get_ticks_usec()
		if result_received or stamp - latest_us > SAMPLE_GAP_US or arrival - _arrived_us > SAMPLE_GAP_US:
			previous = PackedByteArray()
			previous_us = 0
		else:
			previous = latest
			previous_us = latest_us
		latest = data.slice(14)
		latest_us = stamp
		_arrived_us = arrival

# Пока нет пары кадров, показываем первый. После паузы не экстраполируем.
func weight() -> float:
	if previous_us == 0:
		return 1.0
	return clampf(float(Time.get_ticks_usec() - _arrived_us) / (latest_us - previous_us), 0.0, 1.0)
