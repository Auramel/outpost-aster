# Форпост Астер · FX‑03 · Происхождение материалов

20 декабря 2026 года. Исходная версия игры — [Auramel/outpost-aster, ветка main, коммит 9136fd1f](https://github.com/Auramel/outpost-aster/commit/9136fd1fda05238e015c85032571aa6a472a465f). Все ссылки на репозиторий закреплены за этой ревизией.

## Установки и боеприпасы

Обе установки созданы для «Форпоста Астер». Для стенда и масок нагрева использованы игровые GLB. Для каждого файла сверена контрольная сумма объекта Git. Исходные сцены Blender, комплекты деталей и команды экспорта перечислены в [реестре графики](https://github.com/Auramel/outpost-aster/blob/9136fd1fda05238e015c85032571aa6a472a465f/art_source/README.md#L201-L227).

| Установка | Авторский комплект | Игровая модель | Объект Git |
|---|---|---|---|
| Т‑4 «Бульба» | `T4-Bulba-3D.zip` | [bulba_t4.glb](https://github.com/Auramel/outpost-aster/blob/9136fd1fda05238e015c85032571aa6a472a465f/assets/art/models/turrets/bulba_t4.glb) | `33520d01fc38753e2c0f374e35b4a31d61361fb2` |
| Т‑5 «Дредноут» | `T5-Dreadnought-3D-v2.zip` | [dreadnought_t5.glb](https://github.com/Auramel/outpost-aster/blob/9136fd1fda05238e015c85032571aa6a472a465f/assets/art/models/turrets/dreadnought_t5.glb) | `4fc4418527d65af7d953912cb6346c78270f3c51` |

- У Т‑4 ось наклона и 12 центров передних колец взяты из GLB. Порядок пусков и движение кассет сверены с [турелью](https://github.com/Auramel/outpost-aster/blob/9136fd1fda05238e015c85032571aa6a472a465f/scripts/turret.gd) и [сборкой «Бульбы»](https://github.com/Auramel/outpost-aster/blob/9136fd1fda05238e015c85032571aa6a472a465f/scripts/bulba_kit.gd).
- У Т‑5 положение осей, чередование стволов и общий откат заданы в [dreadnought.gd](https://github.com/Auramel/outpost-aster/blob/9136fd1fda05238e015c85032571aa6a472a465f/scripts/dreadnought.gd). Группы деталей следуют [игровой сборке](https://github.com/Auramel/outpost-aster/blob/9136fd1fda05238e015c85032571aa6a472a465f/scripts/dreadnought_kit.gd). Цвета металла обеих установок основаны на [палитре укреплений](https://github.com/Auramel/outpost-aster/blob/9136fd1fda05238e015c85032571aa6a472a465f/scripts/turret_meshes.gd).
- Скрипт `tests/heat_bake.gd` извлекает 14 масок из открытых металлических участков этих моделей. Перед обработкой он проверяет SHA‑256 каждого GLB. Готовые маски лежат в `kit/masks/`.
- Для FX‑03 созданы штатная и кассетная ракеты Т‑4, штатный и усиленный осколочно-фугасный снаряды Т‑5. Профили, разметка и генератор GLB находятся в `kit/ammo/generate.mjs`. В нём использован код подготовки геометрии из FX‑02. Команды повторной сборки и проверки приведены в `kit/ammo/README.md`.

## Общие ресурсы

Атлас `combustion.png` совпадает с атласом из авторского [комплекта FX‑01](https://github.com/Auramel/outpost-aster/blob/9136fd1fda05238e015c85032571aa6a472a465f/art_source/fx01/Aster-FX-01.zip). Внутри этого архива сохранён генератор `source/bake.mjs`. Папка `tests/fx01/` содержит атлас и копии четырёх [скриптов FX‑01](https://github.com/Auramel/outpost-aster/tree/9136fd1fda05238e015c85032571aa6a472a465f/assets/fx01/kit) для автономных проверок. В игре используются действующие ресурсы FX‑01.

Автономный просмотр продолжает [стенд FX‑02](https://github.com/Auramel/outpost-aster/blob/9136fd1fda05238e015c85032571aa6a472a465f/art_source/fx02/Aster-FX-02.zip). В HTML встроены сжатая геометрия, код WebGL 2, шейдеры, интерфейс и шрифт. Шрифт Exo 2 распространяется по [SIL Open Font License 1.1](https://openfontlicense.org/). Авторы — The Exo 2 Project Authors. Использованы наборы Latin и Cyrillic из `@fontsource-variable/exo-2`. Текст лицензии прилагается в `preview/Exo-2-OFL.txt`.

## Что показывает стенд

В `preview/Aster-FX-03.html` и `preview/Aster-FX-03.mp4` можно оценить положение вспышек, форму факела, вид боеприпасов и характер нагрева. Свет и камеры поставлены для крупного плана. Масштаб кадра подобран отдельно для каждой установки. Траектории и время показа у срезов упрощены для осмотра.

При повторе на стенде пропущены пауза между залпами Т‑4 и ожидание перезарядки Т‑5. В игре эти интервалы зависят от ранга. Условия стрельбы и время полёта определяются [правилами боя](https://github.com/Auramel/outpost-aster/blob/9136fd1fda05238e015c85032571aa6a472a465f/docs/PROGRESSION.md#L251-L296) и [баллистикой Godot](https://github.com/Auramel/outpost-aster/blob/9136fd1fda05238e015c85032571aa6a472a465f/scripts/ballistics.gd). Для оценки видимости целей и нагрузки на оборудование требуется отдельная проверка в матче.

Права на игровые модели, знаки и оформление сохраняются за правообладателями проекта. Комплект подготовлен для «Форпоста Астер».
