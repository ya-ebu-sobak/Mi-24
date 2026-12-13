extends RefCounted

# Упаковка готового PackedFloat32Array. Раскладка самого снимка и тип RPC
# не меняются. Отрицательное время отличает часть от старого снимка.
const OFFER := "_snapshot_v1"
const MARK := -1.0
const CHUNK := 1088           # байт, оставляем место для заголовков RPC и ENet
const MAX_BYTES := 262144     # в памяти не больше одного незаконченного снимка
const MASK := (1 << 24) - 1   # число точно представимо во float32
const HEADER := 6             # метка, вылет, номер, размеры до и после упаковки, смещение

var world := 0
var _serial := 0
var _latest := -1
var _size := 0
var _raw_size := 0
var _missing := 0
var _pieces: Array[PackedByteArray] = []

func reset(epoch := 0) -> void:
	world = epoch
	_serial = 0
	_latest = -1
	_pieces.clear()
	_missing = 0

func pack(snapshot: PackedFloat32Array) -> Array[PackedFloat32Array]:
	var packets: Array[PackedFloat32Array] = []
	if world == 0 or snapshot.is_empty() or snapshot.size() > MAX_BYTES / 4:
		return packets
	var raw := snapshot.to_byte_array()
	var body := raw.compress(FileAccess.COMPRESSION_FASTLZ)
	if body.is_empty() or body.size() >= raw.size():
		body = raw
	_serial = (_serial + 1) & MASK
	for offset in range(0, body.size(), CHUNK):
		var header := PackedFloat32Array([MARK, world, _serial, raw.size(), body.size(), offset])
		var packet := header.to_byte_array()
		packet.append_array(body.slice(offset, offset + CHUNK))
		# В хвосте массива — двоичные данные. Не читаем их как числа.
		while packet.size() % 4 != 0:
			packet.append(0)
		# Проверяем целую часть до сборки и вызова распаковщика.
		var checksum := hash(packet)
		var end := packet.size()
		packet.resize(end + 4)
		packet.encode_u32(end, checksum)
		packets.append(packet.to_float32_array())
	return packets

func receive(packet: PackedFloat32Array) -> PackedFloat32Array:
	if world == 0 or packet.size() <= HEADER + 1 or packet.size() > HEADER + 1 + CHUNK / 4:
		return []
	if packet[0] != MARK or packet[1] != world:
		return []
	for i in range(2, HEADER):
		if not is_finite(packet[i]) or packet[i] < 0.0 or packet[i] > MASK or packet[i] != floorf(packet[i]):
			return []
	var serial := int(packet[2])
	var raw_size := int(packet[3])
	var size := int(packet[4])
	var offset := int(packet[5])
	if raw_size > MAX_BYTES or raw_size % 4 != 0 or size > raw_size or offset >= size or offset % CHUNK != 0:
		return []
	var length := mini(size - offset, CHUNK)
	if packet.size() != HEADER + 1 + ceili(length / 4.0):
		return []
	var data := packet.to_byte_array()
	var checksum := data.decode_u32(data.size() - 4)
	data.resize(data.size() - 4)
	if hash(data) != checksum:
		return []
	if _latest != serial:
		# Младшая половина кольца — новый снимок, в том числе после перехода через ноль.
		if _latest >= 0 and ((serial - _latest) & MASK) > (MASK >> 1):
			return []
		_latest = serial
		_size = size
		_raw_size = raw_size
		_pieces.clear()
		_missing = ceili(size / float(CHUNK))
		if _missing > 1:
			_pieces.resize(_missing)
	elif _missing == 0 or size != _size or raw_size != _raw_size:
		return []
	var bytes := data.slice(HEADER * 4, HEADER * 4 + length)
	if not _pieces.is_empty():
		@warning_ignore("integer_division")
		var index := offset / CHUNK
		if not _pieces[index].is_empty():
			return []
		_pieces[index] = bytes
		_missing -= 1
		if _missing > 0:
			return []
		bytes = PackedByteArray()
		for piece in _pieces:
			bytes.append_array(piece)
		_pieces.clear()
	_missing = 0
	if size < raw_size:
		bytes = bytes.decompress(raw_size, FileAccess.COMPRESSION_FASTLZ)
	if bytes.size() != raw_size:
		return []
	return bytes.to_float32_array()
