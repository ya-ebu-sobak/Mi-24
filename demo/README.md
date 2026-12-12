# Далмация, пробные кадры adria0 и adria1

Кадры Godot по [данным высот Mapzen Terrain Tiles, N43E016](https://s3.amazonaws.com/elevation-tiles-prod/skadi/N43/N43E016.hgt.gz). Участок пересчитан на сетку игры, цвета условные, берег приближённый. [Источники и условия](https://github.com/tilezen/joerd/blob/master/docs/attribution.md).

Europe terrain data produced using Copernicus data and information funded by the European Union - EU-DEM layers. Global ETOPO1 terrain data U.S. National Oceanic and Atmospheric Administration. Global GMTED2010 and SRTM terrain data courtesy of the U.S. Geological Survey.

Для повторения примера скачайте и распакуйте N43E016.hgt по ссылке выше в эту папку. Из неё запустите Godot 4.7 командой `godot --rendering-method gl_compatibility --resolution 1280x720 -s islands.gd`. Кадры smooth0.png и smooth1.png сохранятся рядом. Это отдельная сцена, без кампании. Загружаются все участки сразу для снимка. Сглаживание может убрать мелкие острова и заливы.
