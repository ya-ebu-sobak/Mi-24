extends SceneTree

# Без сети проверяем упаковку, потерю и перестановку частей.
const Snapshot = preload("res://snapshot_transport.gd")
const Net = preload("res://net.gd")
var sender := Snapshot.new()
var receiver := Snapshot.new()

func _initialize() -> void:
	call_deferred("_run")

func _noise(count: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 404
	var values := PackedFloat32Array()
	for i in count:
		values.append(rng.randf_range(-100.0, 100.0))
	return values

func _roundtrip(snapshot: PackedFloat32Array) -> void:
	var packets := sender.pack(snapshot)
	assert(not packets.is_empty())
	packets.reverse()
	for i in packets.size():
		var packet := packets[i]
		assert(packet.size() * 4 <= 1120)
		var restored := receiver.receive(packet)
		if i < packets.size() - 1:
			assert(restored.is_empty())
		else:
			assert(restored.to_byte_array() == snapshot.to_byte_array())
		assert(receiver.receive(packet).is_empty())

func _run() -> void:
	sender.reset(1)
	receiver.reset(1)
	var repeated := PackedFloat32Array()
	repeated.resize(900)
	repeated.fill(1.0)
	var small := sender.pack(repeated)
	assert(small.size() == 1 and small[0].size() < repeated.size())
	# Испорченный фрагмент отбрасываем до распаковки и не занимаем его номер.
	var corrupt := small[0].to_byte_array()
	corrupt[Snapshot.HEADER * 4] ^= 1
	assert(receiver.receive(corrupt.to_float32_array()).is_empty())
	assert(receiver.receive(small[0]) == repeated)
	_roundtrip(repeated)
	var noise := _noise(773)
	var pieces := sender.pack(noise)
	assert(pieces.size() > 1 and pieces[0][3] == pieces[0][4])
	_roundtrip(noise)
	# Перевод в массив float и обратно сохраняет двоичные слова без округления.
	var raw := noise.to_byte_array()
	for i in 4:
		raw.encode_u32(i * 4, [0x7f800001, 0xff800011, 0, 0x80000000][i])
	_roundtrip(raw.to_float32_array())
	# Сжатый снимок тоже может занимать несколько пакетов.
	var mixed := noise + noise + noise
	pieces = sender.pack(mixed)
	assert(pieces.size() > 1 and pieces[0][3] > pieces[0][4])
	_roundtrip(mixed)
	# Старый недостающий фрагмент не склеивается с новым вылетом или снимком.
	pieces = sender.pack(noise)
	assert(receiver.receive(pieces[0]).is_empty())
	_roundtrip(repeated)
	for packet in pieces:
		assert(receiver.receive(packet).is_empty())
	pieces = sender.pack(noise)
	assert(receiver.receive(pieces[0]).is_empty())
	receiver.reset(2)
	for packet in pieces:
		assert(receiver.receive(packet).is_empty())
	sender.reset(2)
	sender._serial = Snapshot.MASK - 1
	_roundtrip(noise)
	_roundtrip(repeated)
	# Неверный размер, смещение или номер не портят текущую сборку.
	pieces = sender.pack(noise)
	assert(receiver.receive(pieces[0]).is_empty())
	for pair in [[2, INF], [2, -1], [3, Snapshot.MAX_BYTES + 4], [4, 2.5], [5, 3], [5, NAN]]:
		var invalid := pieces[1].duplicate()
		invalid[pair[0]] = pair[1]
		assert(receiver.receive(invalid).is_empty())
	assert(receiver.receive(pieces[1].slice(0, 10)).is_empty())
	for i in range(1, pieces.size()):
		var result := receiver.receive(pieces[i])
		if i == pieces.size() - 1:
			assert(result.to_byte_array() == noise.to_byte_array())
	_check_bounds()
	_check_legacy()
	print("SNAPSHOT_OK")
	quit()

func _check_bounds() -> void:
	# У самой границы буфера проверяем и сжатый кадр, и полную цепочку частей.
	var frame := PackedFloat32Array()
	assert(sender.pack(frame).is_empty())
	frame.resize(Snapshot.MAX_BYTES >> 2)
	frame.fill(0.0)
	_roundtrip(frame)
	frame = _noise(frame.size())
	_roundtrip(frame)
	frame.append(0.0)
	assert(sender.pack(frame).is_empty())
	sender.reset()
	assert(sender.pack(PackedFloat32Array([1.0])).is_empty())

func _check_legacy() -> void:
	# Прежний хост шлёт обычный массив. Повторы и короткие блоки не доходят до декодера.
	var net := Net.new()
	net.mode = Net.Mode.CLIENT
	net.state = Net.State.IN_GAME
	var data := PackedFloat32Array()
	data.resize(30)
	data[0] = 1.0
	data[10] = 1.0
	net._rpc_snapshot(data)
	net._rpc_snapshot(data)
	data[0] = 2.0
	data[4] = INF
	net._rpc_snapshot(data)
	data[4] = 0.0
	for i in [16, 29]:
		for size in [-1, 1, 0.5, INF, NAN]:
			data[i] = size
			net._rpc_snapshot(data)
		data[i] = 0.0
	var invalid := data.duplicate()
	invalid.resize(31)
	invalid[16] = 1.0
	for code in [-1.0, 0xd800, 0x110000, INF, NAN]:
		invalid[17] = code
		net._rpc_snapshot(invalid)
	assert(net._buf.size() == 1)
	net._rpc_snapshot(data)
	assert(net._buf.size() == 2)
	net.free()
