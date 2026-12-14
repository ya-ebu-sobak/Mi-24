"""Названия городов для обзора Балкан. Python 3.10+, стандартная библиотека."""
from argparse import ArgumentParser
from hashlib import sha256
from io import BytesIO
from json import dumps
from math import cos, radians
from pathlib import Path
from struct import unpack_from
from urllib.request import urlopen
from zipfile import ZipFile

# Natural Earth 1:10m Populated Places 5.1.2, public domain.
URL = "https://naturalearth.s3.amazonaws.com/5.1.2/10m_cultural/ne_10m_populated_places.zip"
SHA256 = "cd149186f03d2603e0410da399b980a4357d0ac32d3a2305a49ed3dffcc41d7b"
OUTPUT = Path(__file__).resolve().parents[2] / "balkans" / "data" / "places.gd"
# Карта и отступ камеры из relief.gd и journey.gd.
WEST, SOUTH, EAST, NORTH = 12, 34, 32, 49
MARGIN = 37_500 / 111_195

# Первые подписи остаются в прежнем порядке и на прежних местах карты.
PRIMARY = {
    "Vienna": (16.37, 48.21), "Budapest": (19.04, 47.50), "Zagreb": (15.98, 45.81),
    "Belgrade": (20.46, 44.81), "Bucharest": (26.10, 44.43), "Sarajevo": (18.41, 43.86),
    "Split": (16.44, 43.51), "Sofia": (23.32, 42.70), "Tirana": (19.82, 41.33),
    "Istanbul": (28.98, 41.01), "Athens": (23.73, 37.98),
}
# Запасные варианты из NAMEALT и NAME_IT нужны только для поиска.
ALTERNATIVES = {"Athens", "Odessa", "Heraklion", "İzmit", "Larissa", "L’Aquila", "Piraeus"}
FOLD = {letter: plain for plain, group in {
    "a": "áâă", "c": "çč", "e": "éë", "g": "ğ", "i": "íı", "o": "óöő",
    "s": "șşš", "t": "țţ", "u": "ü", "е": "ё",
}.items() for letter in group}


def folded(name):
    return "".join(FOLD.get(c, c) for c in name.lower() if c.isalnum())


def read_records(stream):
    # В DBF поля имеют постоянную длину в байтах. Не распаковываем архив на диск.
    header = stream.read(32)
    count, offset, size = unpack_from("<IHH", header, 4)
    fields = {}
    start = 1
    for _ in range((offset - 33) // 32):
        column = stream.read(32)
        name = column[:11].split(b"\0")[0].decode("ascii")
        fields[name] = slice(start, start + column[16])
        start += column[16]
    if stream.read(1) != b"\r" or start != size:
        raise ValueError("Неверная структура DBF")
    for _ in range(count):
        raw = stream.read(size)
        if raw[:1] != b" ":
            continue
        lon, lat = float(raw[fields["LONGITUDE"]]), float(raw[fields["LATITUDE"]])
        if not SOUTH + MARGIN <= lat <= NORTH - MARGIN:
            continue
        edge = MARGIN / cos(radians(lat))
        if WEST + edge <= lon <= EAST - edge:
            names = {key: raw[fields[key]].decode("utf-8").strip() for key in
                     ("NAME_RU", "NAME_EN", "NAMEPAR", "NAMEALT", "NAME_IT", "NAME")}
            yield names, lon, lat, int(raw[fields["SCALERANK"]])


def places(stream):
    rows = {}
    for names, lon, lat, rank in sorted(read_records(stream), key=lambda record: record[3]):
        ru, en = names["NAME_RU"], names["NAME_EN"]
        if not ru or not en:
            raise ValueError("Нет перевода названия")
        # Для Адапазары есть две соседние записи. Берём точку с меньшим
        # SCALERANK, а второе имя сохраняем только как вариант для поиска.
        if (ru, en) in rows:
            current = rows[ru, en]
            if en != "Adapazarı" or rank <= current[0]:
                raise ValueError(f"Повтор названия {en}")
            current[-1].add(folded(names["NAME"]))
            continue
        lon, lat = PRIMARY.get(en, (lon, lat))
        extra = [ru, en, names["NAMEPAR"]]
        if en in ALTERNATIVES:
            extra.append(names["NAMEALT"])
        if en == "Rome":
            extra.append(names["NAME_IT"])
        keys = set(map(folded, extra)) - {"", ru.lower(), en.lower()}
        rows[ru, en] = (rank, lon, lat, ru, en, keys)
    # Не объединяем одноимённые города. Например, два разных города по-русски называются «Печ».
    if len(rows) != 243 or not PRIMARY.keys() <= {en for _, en in rows}:
        raise ValueError("Изменился набор городов")
    order = {name: i for i, name in enumerate(PRIMARY)}
    return sorted(rows.values(), key=lambda row: (order.get(row[4], len(order)), row[0], row[4]))


def generate(raw):
    with ZipFile(BytesIO(raw)) as archive, archive.open("ne_10m_populated_places.dbf") as stream:
        rows = places(stream)
    lines = [
        "# Создано tools/relief/make_places.py из Natural Earth 5.1.2.", "extends RefCounted", "",
        f"const COUNT := {len(rows)}", f"const PRIMARY := {len(PRIMARY)}", "",
        "# Долгота и широта, ранг, названия, варианты поиска.",
        "const ROWS := [",
    ]
    for rank, lon, lat, ru, en, keys in rows:
        labels = ", ".join(dumps(s, ensure_ascii=False) for s in (ru, en, *sorted(keys)))
        lines.append(f"\t[Vector2({lon:.4f}, {lat:.4f}), {rank}, {labels}],")
    lines.append("]")
    for label, index in (("RU", 3), ("EN", 4)):
        order = sorted(range(len(rows)), key=lambda i: folded(rows[i][index]))
        lines.extend(["", f"const {label} := ["])
        for pos in range(0, len(rows), 20):
            lines.append("\t" + ", ".join(map(str, order[pos:pos + 20])) + ",")
        lines.append("]")
    lines.extend(["", "const FOLD := {"])
    for plain in sorted(set(FOLD.values())):
        lines.append("\t" + " ".join(f'"{c}": "{k}",' for c, k in FOLD.items() if k == plain))
    lines.append("}\n")
    return "\n".join(lines)


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=Path, required=True, help="ZIP Natural Earth вне проекта")
    parser.add_argument("--download", action="store_true", help="Загрузить архив, если его ещё нет")
    parser.add_argument("--output", type=Path, default=OUTPUT)
    parser.add_argument("--check", action="store_true", help="Сверить готовую таблицу без перезаписи")
    args = parser.parse_args()
    download = args.download and not args.archive.exists()
    if download:
        with urlopen(URL, timeout=60) as source:
            raw = source.read(3_000_000)
    else:
        raw = args.archive.read_bytes()
    if sha256(raw).hexdigest() != SHA256:
        raise ValueError("Не совпадает SHA-256 архива Natural Earth")
    if download:
        args.archive.parent.mkdir(parents=True, exist_ok=True)
        args.archive.write_bytes(raw)
    text = generate(raw)
    if args.check:
        if args.output.read_text(encoding="utf-8") != text:
            raise ValueError("Таблица не совпадает с исходными данными")
    else:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(text, encoding="utf-8", newline="\n")
    print(args.output, sha256(text.encode()).hexdigest())


if __name__ == "__main__":
    main()
