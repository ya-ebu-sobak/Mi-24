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

## Проверка на слабом ПК · Performance check

В каталоге проекта запустите команду ниже. Подставьте путь к распакованному файлу. В Windows используйте консольную версию Godot. Оставьте окно открытым и не сворачивайте его. Повторите с добавлением `--no-clouds --simple-water` в конец команды. Проверьте, что в первом запуске оба эффекта включены в настройках. Тест сам настройки не меняет.

Run from the project directory with the extracted file path. Use the Godot console executable on Windows. Keep the window visible. Repeat with `--no-clouds --simple-water` appended. Check that both effects are enabled for the first run. The test leaves your settings unchanged.

```sh
godot --rendering-method gl_compatibility --resolution 1280x720 --disable-vsync -s tests/split_benchmark.gd -- --split-preview="/path/to/N43E016.hgt"
```

После прогрева камера проходит 20,8 км за 260 кадров. Это ускоренная проверка подгрузки, без кампании. В конце консоль покажет две строки начиная с `SPLIT_BENCH`. Сравните `p95_ms` при одинаковом разрешении. Чем меньше, тем лучше. Для 95% кадров время не превышает это значение. `load_ms` — время до первого кадра с рельефом, `peak_chunks` — максимум участков в кэше, `misses` — кадры, когда под камерой нет готового участка. Ожидается ноль пропусков.

After warmup the camera travels 20.8 km in 260 frames. This stresses terrain streaming without the campaign. Compare the two console lines starting at `SPLIT_BENCH` at the same resolution. Lower `p95_ms` is better. At least 95% of frames took that long or less. `load_ms` measures time to the first terrain frame, `peak_chunks` counts peak cached tiles and `misses` counts frames missing the camera tile. Expect zero misses.
