# Сплит · Split

Скачайте [высоты Mapzen N43E016](https://s3.amazonaws.com/elevation-tiles-prod/skadi/N43/N43E016.hgt.gz) и распакуйте файл вне папки игры. Запустите из каталога проекта, указав полный путь к файлу.

Download the [Mapzen elevation tile](https://s3.amazonaws.com/elevation-tiles-prod/skadi/N43/N43E016.hgt.gz) and decompress it outside the game folder. From the project root, pass the absolute path to the extracted file.

```sh
godot -- --split-preview="/path/to/N43E016.hgt"
```

При загрузке **Esc** отменяет подготовку рельефа и возвращает в меню. Масштаб отрисовки и сглаживание берутся из настроек графики ещё до первого кадра. Стрелки переводят камеру на ручное управление. Пробел останавливает или продолжает пролёт на восток. Home возвращает к началу, Esc открывает главное меню. Камера держится в стороне от краёв карты. Сохранения не нужны. Файл проверяется по размеру и SHA-256. Острова мельче шага сетки (57 м) могут отсутствовать.

During loading, **Esc** cancels elevation processing and returns to the menu. The preview uses the saved render scale and MSAA from its first frame. Arrow keys steer manually. Space pauses or resumes the eastbound tour. Home restarts it and Esc opens the main menu. The camera stays away from the map edges. No save is required. The loader checks file size and SHA-256. Islands smaller than the 57 m grid spacing may be missing.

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

После прогрева камера проходит 20,8 км за 260 кадров. Это ускоренная проверка подгрузки, без кампании. В конце консоль покажет две строки начиная с `SPLIT_BENCH`. Сравните `p95_ms` при одинаковом разрешении. Чем меньше, тем лучше. Для 95% кадров время не превышает это значение. `load_ms` — время до первого кадра с рельефом, `peak_chunks` — максимум участков в кэше, `misses` — кадры, когда под камерой нет готового участка. `view_misses` считает кадры с пробелом в прямоугольнике от камеры до дальних углов экрана. Оба счётчика должны быть нулевыми.

After warmup the camera travels 20.8 km in 260 frames. This stresses terrain streaming without the campaign. Compare the two console lines starting at `SPLIT_BENCH` at the same resolution. Lower `p95_ms` is better. At least 95% of frames took that long or less. `load_ms` measures time to the first terrain frame, `peak_chunks` counts peak cached tiles and `misses` counts frames missing the camera tile. `view_misses` counts frames with any missing tile in the rectangle from the camera to the two far corners at sea level. Both counts should be zero.

## Проверка поворотов · Checking turns

Для проверки границ и диагонали запустите команду ниже. Она проверит 135 точек в каждом из 2 166 шагов при трёх соотношениях сторон. При успехе появится `SPLIT_PREVIEW_OK` без ошибок. Этот тест не измеряет FPS.

This headless test samples 135 points at each of 2,166 steps along the map edges and a diagonal. It repeats the route at three aspect ratios. Expect `SPLIT_PREVIEW_OK` with no errors. It does not measure FPS.

```sh
godot --headless -s tests/split_preview.gd -- --split-preview="/path/to/N43E016.hgt" --expect-split --turns
```

### Контрольный замер · Reference run

Godot 4.7.2, Mesa llvmpipe, 1280 × 720, два запуска с облаками и рябью на каждый вариант. Two runs per version with both effects on.

| Версия / Version | До первого кадра / First frame | p95 | Максимум участков / Peak tiles |
| --- | ---: | ---: | ---: |
| `a90272f` | 1.58–1.67 s | 44.6–48.6 ms | 30 |
| С запасом / Prefetch | 1.36–1.39 s | 44.7–45.0 ms | 28 |

На прямой видимых пропусков не было. На маршруте с поворотами пропуски в проверяемых точках встречались в 38 кадрах из 6 498. После изменения их не было. Максимум участков на этом маршруте вырос с 35 до 36. Это программная отрисовка. Для оценки плавности на слабой видеокарте нужен отдельный замер.

The straight route showed no gaps in either version. On the turning route, 38 of 6,498 steps previously missed at least one sampled tile. With prefetch the count was zero and the peak cache grew from 35 to 36 tiles. These software-rendering results do not establish performance on a physical GPU.

### Окно вне экрана · Offscreen test

Windows, Godot 4.7.2, GTX 1080 Ti, OpenGL, 1280 × 720, 100%, MSAA 0. Два прогона по 260 кадров на строку. Окно за краем рабочего стола, в стенде вместо ожидания кадра вызван `RenderingServer.force_draw()`. Это время работы стенда, по нему нельзя предсказать FPS в игре. Память — пик статических выделений Godot, без видеопамяти.

Two 260-frame runs per row. The harness used `RenderingServer.force_draw()` in place of waiting for the render signal in an offscreen window. These are harness timings, not in-game FPS. Memory is Godot's peak static allocation, excluding VRAM.

| Вариант / Version | Загрузка / Load | p50 | p95 | Пик / Peak |
| --- | ---: | ---: | ---: | ---: |
| `4980d21` | 3.94–4.56 s | 1.03–1.10 ms | 6.24–6.76 ms | 61.7 MiB |
| Фоновая загрузка / Worker | 3.30–3.45 s | 0.63–0.70 ms | 4.86–5.40 ms | 63.1 MiB |
| `4980d21`, без облаков и ряби / simple | 3.65–4.06 s | 0.94–1.15 ms | 6.02–6.04 ms | 61.7 MiB |
| Фоновая загрузка / Worker, simple | 3.46–3.62 s | 0.72–0.95 ms | 5.36–5.51 ms | 63.1 MiB |

На прямой оба счётчика пропусков остались на нуле, в кэше было до 28 участков. В тесте с поворотами на трёх форматах экрана после переноса вычислений в поток пропусков 0 из 6 498, максимум 36 участков. Совпала контрольная сумма сетки из 707 281 высоты.

Both straight-route counters stayed at zero with up to 28 cached tiles. The worker also passed the turning test at all three aspect ratios with 0 misses in 6,498 steps, at most 36 tiles and the same checksum for all 707,281 heights.
