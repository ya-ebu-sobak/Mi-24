# Сплит · Split

Скачайте [высоты Mapzen N43E016](https://s3.amazonaws.com/elevation-tiles-prod/skadi/N43/N43E016.hgt.gz) и распакуйте файл вне папки игры. Запустите из каталога проекта, указав полный путь к файлу.

Download the [Mapzen elevation tile](https://s3.amazonaws.com/elevation-tiles-prod/skadi/N43/N43E016.hgt.gz) and decompress it outside the game folder. From the project root, pass the absolute path to the extracted file.

```sh
godot -- --split-preview="/path/to/N43E016.hgt"
```

Стрелки переводят камеру на ручное управление. Пробел останавливает или продолжает пролёт на восток. Home возвращает к началу, Esc открывает главное меню. Камера держится в стороне от краёв карты. Сохранения не нужны. Файл проверяется по размеру и SHA-256. Острова мельче шага сетки (57 м) могут отсутствовать.

Arrow keys steer manually. Space pauses or resumes the eastbound tour. Home restarts it and Esc opens the main menu. The camera stays away from the map edges. No save is required. The loader checks file size and SHA-256. Islands smaller than the 57 m grid spacing may be missing.

```sh
godot --headless --fixed-fps 60 --quit-after 800 -s tests/split_preview.gd -- --split-preview="/path/to/N43E016.hgt" --expect-split
```

[Источники данных · Attribution](https://github.com/tilezen/joerd/blob/master/docs/attribution.md)

Europe terrain data produced using Copernicus data and information funded by the European Union - EU-DEM layers. Global ETOPO1 terrain data U.S. National Oceanic and Atmospheric Administration. Global GMTED2010 and SRTM terrain data courtesy of the U.S. Geological Survey.
