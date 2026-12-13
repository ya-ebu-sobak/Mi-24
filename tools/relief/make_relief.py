"""Рельеф Балкан из ETOPO 2022. Python 3.10+, NumPy и Pillow с libtiff."""
from argparse import ArgumentParser
from hashlib import sha256
from pathlib import Path
from urllib.request import urlopen
import zlib

import numpy as np
from PIL import Image

# NOAA NCEI, ETOPO 2022 (CC0-1.0), https://doi.org/10.25921/fd45-gt74
ROOT = "https://www.ngdc.noaa.gov/mgg/global/relief/ETOPO2022/data/15s/15s_surface_elev_gtif/"
TILES = {
    "N45E000": "86f7ba59e904807fee7e035ada1ad8e761fd89d658574e91efa9e0e727f8d5d0",
    "N45E015": "b4983c653eeb75a5a88d0dd5887192f3416aefa211e147e17a0298404cf2d5ea",
    "N45E030": "f4d1005d3c43defc9e33260e119e4d36ad5fc18f7d452febf13f3d6223fb4c73",
    "N60E000": "d69dbf93dcf2f11fb008a57223da41092921ea2f81ef6eeb1807d50609586557",
    "N60E015": "70f4cc2bb28724db6616182f449ac33b649cc137539d6913a78b8128b4c4eb9c",
    "N60E030": "9580d9245cd34cedf531ac1176e9b455a891800ebc460919161dd2f56411917a",
}
WEST, NORTH, EAST, SOUTH = 12, 49, 32, 34
STEP = 240  # 15 угловых секунд
SHA256 = "9ee028a529f6045ebc799c3bba3b3409d4f035f2699ecff4e6512f2ca6006964"
BAND_BYTES = 106 * 4801 * 2
OUTPUT = Path(__file__).resolve().parents[2] / "balkans" / "data"


def source(key, folder, download):
    filename = f"ETOPO_2022_v1_15s_{key}_surface.tif"
    path = folder / filename
    if not path.is_file() and download:
        folder.mkdir(parents=True, exist_ok=True)
        print(f"NOAA {key}", flush=True)
        with urlopen(ROOT + filename, timeout=120) as response:
            raw = response.read(42_000_000)
        if sha256(raw).hexdigest() != TILES[key]:
            raise ValueError(f"Не совпадает SHA-256 загрузки {key}")
        path.write_bytes(raw)
    if sha256(path.read_bytes()).hexdigest() != TILES[key]:
        raise ValueError(f"Не совпадает SHA-256 файла {path}")
    return path


def mosaic(folder, download):
    # Отступ на один пиксель со всех сторон нужен для крайних узлов.
    h, w = (NORTH - SOUTH) * STEP, (EAST - WEST) * STEP
    grid = np.full((h + 2, w + 2), np.nan, dtype=np.float32)
    for key in TILES:
        west, north = int(key[4:]), int(key[1:3])
        with Image.open(source(key, folder, download)) as image:
            origin, scale = image.tag_v2[33922], image.tag_v2[33550]
            if (image.size != (3600, 3600) or origin[:5] != (0, 0, 0, west, north)
                    or scale[:2] != (1 / STEP, 1 / STEP) or image.mode != "F"):
                raise ValueError(f"Изменились координаты или формат {key}")
            x, y = 1 + (west - WEST) * STEP, 1 + (NORTH - north) * STEP
            x0, x1 = max(0, x), min(w + 2, x + image.width)
            y0, y1 = max(0, y), min(h + 2, y + image.height)
            area = grid[y0:y1, x0:x1]
            if not np.isnan(area).all():
                raise ValueError(f"Повторное покрытие {key}")
            area[:] = np.asarray(image)[y0 - y:y1 - y, x0 - x:x1 - x]
    # Пропущенные участки и код NoData (-99999) не превращаем в воду.
    if not (np.isfinite(grid).all() and grid.min() > -12000 and grid.max() < 9000):
        raise ValueError("Неполное покрытие или неверные высоты")
    return grid


def resample(grid):
    h, w = grid.shape
    out = np.empty((h - 1, w - 1), dtype="<i2")
    for row in range(0, h - 1, 128):
        block = out[row:row + 128]
        block[:] = heights(grid[row:], block.shape)
    return out


def heights(grid, shape):
    # Высоты заданы в центрах пикселей. На узле долгот и широт усредняем
    # четыре соседних центра после склейки, в том числе на границах файлов.
    total = np.zeros(shape, dtype=np.float64)
    land = np.zeros(shape, dtype=np.uint8)
    dry = np.zeros(shape, dtype=np.float64)
    for y in range(2):
        for x in range(2):
            part = grid[y:y + shape[0], x:x + shape[1]]
            total += part
            land += part > 0
            dry += np.maximum(part, 0)
    # На берегу решает большинство. При равенстве берём знак средней высоты.
    # Глубина моря не снижает высоту суши по соседству.
    solid = (land >= 3) | ((land == 2) & (total > 0))
    return np.where(solid, np.maximum(1, np.rint(dry / 4)), 0)


def package(raw, output):
    if sha256(raw).hexdigest() != SHA256:
        raise ValueError("Не совпадает SHA-256 всей сетки")
    bands = [zlib.compress(raw[i:i + BAND_BYTES], 9) for i in range(0, len(raw), BAND_BYTES)]
    if max(map(len, bands)) >= 670_000:
        raise ValueError("Превышен размер полосы")
    output.mkdir(parents=True, exist_ok=True)
    checks = ["# Создано tools/relief/make_relief.py", "extends RefCounted", "", "const SHA256 := ["]
    for index, band in enumerate(bands):
        (output / f"band{index:02d}.etopo").write_bytes(band)
        checks.append(f'\t"{sha256(band).hexdigest()}",')
    checks.append("]\n")
    (output / "hashes.gd").write_text("\n".join(checks), encoding="utf-8", newline="\n")
    print(output, len(bands), sum(map(len, bands)), SHA256)


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--tiles", type=Path, default=Path("noaa"))
    parser.add_argument("--download", action="store_true", help="Загрузить отсутствующие файлы NOAA")
    parser.add_argument("--output", type=Path, default=OUTPUT, help="Каталог игровых данных")
    args = parser.parse_args()
    package(resample(mosaic(args.tiles, args.download)).tobytes(), args.output)


if __name__ == "__main__":
    main()
