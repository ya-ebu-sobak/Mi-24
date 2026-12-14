# Рельеф Балкан · Balkan terrain

NOAA National Centers for Environmental Information (2022). [ETOPO 2022 15 Arc-Second Global Relief Model](https://doi.org/10.25921/fd45-gt74). Accessed 2026-12-13. [NOAA metadata and CC0-1.0 dedication](https://www.ncei.noaa.gov/metadata/geoportal/rest/metadata/item/gov.noaa.ngdc.mgg.dem%3Aetopo_2022/html) · [Source GeoTIFFs](https://www.ngdc.noaa.gov/mgg/global/relief/ETOPO2022/data/15s/15s_surface_elev_gtif/).

Шесть участков ETOPO объединены в сетку от 12° до 32° в. д. и от 34° до 49° с. ш. Высоты в метрах относительно геоида EGM2008. На берегу граница суши приблизительная, мелкие острова и узкие проливы могут пропадать. Данные подготовлены для визуализации в игре.

Six ETOPO tiles cover 12°–32° E and 34°–49° N. Elevations are meters above the EGM2008 geoid. The shoreline is approximate. Small islands and narrow channels can disappear. This grid is for in-game visualization.

## Воспроизведение · Rebuild

Для пересборки нужны Python 3.10+, NumPy и Pillow с libtiff. Запустите команду из корня проекта, указав папку для исходников вне репозитория. Команда проверит SHA-256 шести файлов NOAA (всего 185 МБ), соберёт сетку и обновит 34 полосы рельефа и `hashes.gd` в `balkans/data/`. С готовыми файлами NOAA уберите `--download` для работы без сети.

Run from the project root with Python 3.10+, NumPy and a libtiff-enabled Pillow. Choose a cache directory outside the repository. The script verifies all six NOAA tiles (185 MB total) and the assembled grid. It writes 34 bands and `hashes.gd` into `balkans/data/`. Omit `--download` for offline use with cached tiles.

```sh
python tools/relief/make_relief.py --download --tiles ../relief-cache
```

Сетка WGS84 содержит 4801 × 3601 узел с шагом 15″, включая крайние точки. Высоты берутся по четырём соседним центрам пикселей. Ноль означает море, положительные значения означают сушу. Каждая полоса сжата zlib. В распакованном виде это целые 16-битные значения со знаком, младшим байтом вперёд, с запада на восток по строкам с севера на юг.

The 4801 × 3601 WGS84 grid includes both endpoints at 15″ intervals. Each node uses the four adjacent pixel centers. Sea is zero and land is positive. Each zlib stream holds rows of signed little-endian 16-bit integers ordered west to east, from north to south.

SHA-256 · `9ee028a529f6045ebc799c3bba3b3409d4f035f2699ecff4e6512f2ca6006964` (34,576,802 bytes)

## Обзорная карта · Overview

Для обзорной карты взяты те же файлы NOAA. Цвет передаёт высоту суши и глубину моря. Затенение подчёркивает склоны.

The overview uses the same NOAA tiles. Color represents elevation and ocean depth. Hillshading highlights slopes.

```sh
python tools/relief/make_overview.py --tiles ../relief-cache
```

## Города на карте · Place names

[Natural Earth, Populated Places 1:10m, 5.1.2](https://www.naturalearthdata.com/downloads/10m-cultural-vectors/10m-populated-places/) · [Public domain](https://www.naturalearthdata.com/about/terms-of-use/) · [ZIP](https://naturalearth.s3.amazonaws.com/5.1.2/10m_cultural/ne_10m_populated_places.zip) · 2026-12-14.

В справочнике 243 города в пределах движения камеры. У первых 11 подписей сохранены прежние точки на карте. Для остальных взяты долгота и широта из Natural Earth. Названия на русском и английском дополнены вариантами написания для поиска. Две записи Адапазары объединены. Ранг помогает выбрать подписи при нехватке места. Границы и административные данные в таблицу не входят.

The offline index covers 243 places within the camera limits. The first 11 labels keep their original map positions. The other points use Natural Earth longitude and latitude. Search includes alternate spellings of the Russian and English names. Two records for Adapazarı share one entry. Scale rank helps prioritize labels on a crowded map. The table omits borders and administrative data.

Для пересборки достаточно Python 3.10+. Архив храните вне проекта. Уберите `--download` для работы без сети и добавьте `--check` для проверки без перезаписи.

Rebuild with Python 3.10+ and its standard library. Keep the ZIP outside the project. Omit `--download` for offline use and add `--check` to verify the table without rewriting it.

```sh
python tools/relief/make_places.py --download --archive ../relief-cache/ne_10m_populated_places.zip
```

ZIP SHA-256 · `cd149186f03d2603e0410da399b980a4357d0ac32d3a2305a49ed3dffcc41d7b`
