extends RefCounted

# Рабочий поток владеет файлом, буферами и результатом. Узлы и материалы
# создаёт только основной поток после получения готовой сетки.
const Terrain = preload("res://split/terrain.gd")
const SEA_FLOOR := -7.0
# SHA-256 распакованной плитки Mapzen N43E016.hgt.
const HGT_SHA256 := "ed6f89472bcd1a7ac84ccdab64d4d331030c44bedb5e1f60fbf16c1bb80ef207"
const HGT_SIDE := 3601
const HGT_BYTES := HGT_SIDE * HGT_SIDE * 2

var _mutex := Mutex.new()
var _cancelled := false
var _percent := 0

func cancel() -> void:
	_mutex.lock()
	_cancelled = true
	_mutex.unlock()

func progress() -> int:
	_mutex.lock()
	var percent := _percent
	_mutex.unlock()
	return percent

func _step(percent: int) -> bool:
	_mutex.lock()
	_percent = percent
	var stop := _cancelled
	_mutex.unlock()
	return stop

func prepare(path: String) -> PackedFloat32Array:
	var empty := PackedFloat32Array()
	if path.is_empty() or _step(0):
		return empty
	var file := FileAccess.open(path, FileAccess.READ)
	if not file or file.get_length() != HGT_BYTES:
		return empty
	var digest := HashingContext.new()
	if digest.start(HashingContext.HASH_SHA256) != OK:
		return empty
	var raw := PackedByteArray()
	while raw.size() < HGT_BYTES:
		if _step(10 * raw.size() / HGT_BYTES):
			return empty
		var chunk := file.get_buffer(mini(524288, HGT_BYTES - raw.size()))
		if chunk.is_empty() or digest.update(chunk) != OK:
			return empty
		raw.append_array(chunk)
	file.close()
	if digest.finish().hex_encode() != HGT_SHA256:
		return empty
	return _sample_grid(raw)

# Весь квадрат вычисляем до разбиения на участки. Соседи на границе получают
# одинаковые высоты, нормали и цвет независимо от направления движения.
func _sample_grid(raw: PackedByteArray) -> PackedFloat32Array:
	var n := Terrain.GRID_N
	var stride := n + 1
	var hs := PackedFloat32Array()
	hs.resize(stride * stride)
	var rows := PackedInt32Array()
	for j in stride:
		var z := roundi(3600 * (0.56 + (float(j) / n - 0.5) * Terrain.SIZE / 111120))
		rows.append(z * HGT_SIDE)
	for i in stride:
		if i % 16 == 0 and _step(10 + i * 30 / stride):
			return PackedFloat32Array()
		var x := roundi(3600 * (0.50 + (float(i) / n - 0.5) * Terrain.SIZE / 80700))
		for j in stride:
			var index := 2 * (rows[j] + x)
			var h := raw[index] * 256 + raw[index + 1]
			if h >= 32768:
				h -= 65536
			hs[i * stride + j] = h if h > 1 else SEA_FLOOR
	_smooth_coast(hs, n)
	return PackedFloat32Array() if _step(100) else hs

func _smooth_coast(hs: PackedFloat32Array, n: int) -> void:
	var stride := n + 1
	# Два прохода по общей сетке. Отдельный снимок сохраняет порядок выборки.
	for pass_id in 2:
		var src := hs.duplicate()
		for i in range(1, n):
			if i % 8 == 0 and _step(40 + pass_id * 30 + i * 30 / n):
				return
			for k in range(i * stride + 1, (i + 1) * stride - 1):
				var center := src[k]
				if center > 16:
					continue
				var a := k - stride
				var b := k + stride
				# На ровном дне все девять отсчётов равны, фильтр ничего не меняет.
				if center == SEA_FLOOR and src[k - 1] == SEA_FLOOR and src[k + 1] == SEA_FLOOR \
						and src[a - 1] == SEA_FLOOR and src[a] == SEA_FLOOR and src[a + 1] == SEA_FLOOR \
						and src[b - 1] == SEA_FLOOR and src[b] == SEA_FLOOR and src[b + 1] == SEA_FLOOR:
					continue
				# Веса 1:2:1 по обеим осям, без внутреннего цикла по смещениям.
				var top := minf(src[a - 1], 12) + 2 * minf(src[a], 12) + minf(src[a + 1], 12)
				var mid := minf(src[k - 1], 12) + 2 * minf(center, 12) + minf(src[k + 1], 12)
				var low := minf(src[b - 1], 12) + 2 * minf(src[b], 12) + minf(src[b + 1], 12)
				var mean := (top + 2 * mid + low) / 16.0
				var height := lerpf(center, mean, 1.0 - smoothstep(5, 16, center))
				# Оставляем острова над водой, а узкие проливы под водой.
				hs[k] = maxf(height, Terrain.WATER_LEVEL + 0.6) if center > Terrain.WATER_LEVEL else minf(height, Terrain.WATER_LEVEL - 0.6)
