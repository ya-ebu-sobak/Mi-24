extends RefCounted

# Высоты в метрах. Строки идут с севера на юг, столбцы с запада на восток.
# Обе крайние точки входят в сетку. Один отсчёт занимает два байта (int16 LE).
const SEA_FLOOR := -7.0
var bounds := Rect2()
var _width := 0
var _height := 0
var _data := PackedByteArray()
var _sx := 0.0
var _sz := 0.0

func set_grid(area: Rect2, width: int, height: int, data: PackedByteArray) -> bool:
	if not area.is_finite() or not area.has_area() or width < 2 or height < 2:
		return false
	if width > data.size() or height > data.size() or width * height * 2 != data.size():
		return false
	bounds = area
	_width = width
	_height = height
	_data = data
	_sx = (width - 1) / area.size.x
	_sz = (height - 1) / area.size.y
	return true

func intervals_per_degree() -> float:
	return maxf(_sx, _sz)

func sample(longitude: float, latitude: float) -> float:
	var x := (longitude - bounds.position.x) * _sx
	var z := (bounds.end.y - latitude) * _sz
	if not is_finite(x) or not is_finite(z) or x < 0.0 or z < 0.0 or x > _width - 1 or z > _height - 1:
		return SEA_FLOOR
	var i := mini(int(x), _width - 2)
	var j := mini(int(z), _height - 2)
	var p := (j * _width + i) * 2
	var a := _data.decode_s16(p)
	var b := _data.decode_s16(p + 2)
	p += _width * 2
	var c := _data.decode_s16(p)
	var d := _data.decode_s16(p + 2)
	if maxi(maxi(a, b), maxi(c, d)) <= 0:
		return SEA_FLOOR
	x -= i
	z -= j
	if mini(mini(a, b), mini(c, d)) > 0:
		return lerpf(lerpf(a, b, x), lerpf(c, d, x), z)
	# У моря отдельно интерполируем долю суши. Иначе скала в 300 м
	# растянет берег почти до следующего морского отсчёта.
	var coast := lerpf(lerpf(float(a > 0), float(b > 0), x), lerpf(float(c > 0), float(d > 0), x), z)
	if coast < 0.45:
		return SEA_FLOOR * (1.0 - smoothstep(0.0, 0.45, coast))
	var h := lerpf(lerpf(maxi(a, 0), maxi(b, 0), x), lerpf(maxi(c, 0), maxi(d, 0), x), z)
	return h * smoothstep(0.45, 0.91, coast)

# Если весь ряд попал на узлы сетки, соседние высоты не нужны.
# Для дробного шага и за краем области оставляем обычную интерполяцию.
func sample_node_row(lon: float, lat: float, delta: float, dst: PackedFloat32Array, start: int, count: int) -> bool:
	var stride := delta * _sx
	if not is_finite(stride) or stride < 0.5 or stride > _width:
		return false
	var step := roundi(stride)
	var x := (lon - bounds.position.x) * _sx
	var z := (bounds.end.y - lat) * _sz
	if not is_finite(x) or not is_finite(z) or start < 0 or count < 1 or count > dst.size() - start:
		return false
	if x < 0 or z < 0 or z > _height - 1 or x + (count - 1) * stride > _width - 1:
		return false
	var i := roundi(x)
	var j := roundi(z)
	# Допуск только на погрешность перевода градусов в индексы.
	if absf(stride - step) * count > 1e-9 or absf(x - i) > 1e-9 or absf(z - j) > 1e-9:
		return false
	var p := (j * _width + i) * 2
	for k in range(start, start + count):
		var h := _data.decode_s16(p)
		dst[k] = float(h) if h > 0 else SEA_FLOOR
		p += 2 * step
	return true
