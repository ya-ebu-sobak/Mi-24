"""Растровый фон обзорной карты из цифровой модели высот ETOPO 2022."""
from argparse import ArgumentParser
from pathlib import Path

import numpy as np
from PIL import Image

from make_relief import OUTPUT, mosaic


def mean(data):
    # Группы 4 × 3 ячейки дают почти квадратный пиксель у 42° с. ш.
    return data.reshape(1200, 3, 1200, 4).mean(axis=(1, 3), dtype=np.float32)


def blur(z, radius):
    # Два одномерных скользящих окна. Повторяем крайние высоты на границе региона.
    for _ in range(2):
        pad = np.pad(z.T, [(0, 0), (radius + 1, radius)], mode="edge")
        sums = np.cumsum(pad, axis=1, dtype=np.float64)
        width = radius * 2 + 1
        z = ((sums[:, width:] - sums[:, :-width]) / width).astype(np.float32)
    return z


def light(h, gain):
    # Рассеянное освещение с северо-запада. Тон зависит от крутизны склона.
    y, x = np.gradient(h * (gain / 1390.0))
    return (0.78 * x + 0.62 * y + 0.62) / np.sqrt(1 + x*x + y*y) - 0.62


def ramp(z, stops):
    scale = list(stops)
    colors = [bytes.fromhex(code) for code in stops.values()]
    return np.stack([np.interp(z, scale, [c[i] for c in colors]) for i in range(3)], axis=-1).astype(np.float32)


def relief(raw):
    dry = mean(raw > 0)
    h = mean(np.maximum(0, raw))
    levels = h / np.maximum(dry, 1 / 12)
    depth = mean(np.maximum(0, -raw)) / np.maximum(1 - dry, 1 / 12)
    ground = ramp(levels, {0: "7daa8c", 100: "95b58a", 300: "b4bf8c", 650: "c8bb89",
                           1000: "d3b585", 1450: "c99c76", 2000: "bfa890", 2850: "f6efdd"})
    # Комбинация разных масштабов сохраняет и хребты, и мелкие долины.
    mid, far = blur(h, 2), blur(h, 8)
    shade = 0.60 * light(h, 4.2) + 0.27 * light(mid, 7.0) + 0.13 * light(far, 11.0)
    ground += shade[:, :, None] * np.array([98, 91, 77], dtype=np.float32)
    ground += np.clip((h - far) / 24, -12, 18)[:, :, None]
    sea = ramp(depth, {0: "71b5b3", 50: "5197a3", 150: "3f8499", 400: "296b86",
                       900: "225879", 1800: "1d4867", 3000: "173958", 5300: "142d47"})
    sea -= light(blur(depth, 1), 3.0)[:, :, None] * 9
    sea += blur(dry, 2)[:, :, None] * 55
    # На берегу доля суши в пикселе даёт плавный край и сохраняет небольшие острова.
    cover = dry[:, :, None]
    return np.clip(sea + (ground - sea) * cover, 0, 255).round().astype(np.uint8)


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--tiles", type=Path, default=Path("noaa"))
    parser.add_argument("--download", action="store_true")
    parser.add_argument("--output", type=Path, default=OUTPUT / "overview.png")
    args = parser.parse_args()
    # Убираем однопиксельный запас для интерполяции, нужный только трёхмерной сетке.
    raw = mosaic(args.tiles, args.download)[1:-1, 1:-1]
    image = Image.fromarray(relief(raw)).quantize(colors=256, dither=Image.Dither.NONE)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    image.save(args.output, format="PNG", optimize=True)
    print(args.output, args.output.stat().st_size)


if __name__ == "__main__":
    main()
