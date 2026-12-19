# Графика «Форпоста Астер»

## Выстрелы FX‑03 · 20 декабря 2026 года, от `11f81fc`

[Архив автора](fx03/Aster-FX-03.zip) хранит генератор боеприпасов `kit/ammo/generate.mjs`, выпечку масок `tests/heat_bake.gd`, исходники и обе версии просмотра в HTML и MP4. [Происхождение](fx03/SOURCES.md) · [Лицензия шрифта Exo 2](fx03/Exo-2-OFL.txt). Для автономного импорта распакуйте в отдельный каталог под `.tools/tmp/`.

В [игровом комплекте](../assets/fx03/kit/) четыре GLB, 14 масок из игровых Т‑4 и Т‑5, модули нагрева, вспышки и полёта. Материалы нагрева и атлас взяты из FX‑01. В игровой копии `charge.gd` увеличена яркость тонкой кромки Т‑4 в диапазоне видимого нагрева. Кривая остывания сохранена. [Проверки, методика и кадры](../docs/FX_03.md).

## Выстрелы FX‑02 · 20 декабря 2026 года, от `4749c12`

[Комплект автора](fx02/Aster-FX-02.zip) содержит просмотр в HTML и MP4, генератор и профили боеприпасов, исходники материалов, проверку окон выброса и выпечку пяти масок нагрева. [Происхождение](fx02/SOURCES.md) и [лицензия Exo 2](fx02/Exo-2-OFL.txt) сохранены рядом. Распаковывайте архив за пределами импортируемого дерева проекта.

В [игровом комплекте](../assets/fx02/kit/) четыре скрипта, пять масок, дротик Т‑2, снаряд Т‑3 и два уровня детализации стреляной гильзы. Целый патрон остался в архиве, подача закрыта. Атлас, нагрев и лимит газа общие с [FX‑01](../assets/fx01/kit/). [Контроль геометрии и кадры](../docs/FX_02.md).

## Арсенал оператора · 19 декабря 2026 года, от `92fb741`

[Витрина, исходники и порядок экспорта](arsenal/README.md) для восьми предметов и трёх модулей RM‑4. В матче установлены RM‑4 и семь новых моделей из [каталога арсенала](../assets/art/models/arsenal). [Стойка и обмен](../docs/UI.md#арсенал-склада) доступны на складе. [Тест](../tests/arsenal.gd) сохраняет кадры из игровой сцены.

## Выстрелы FX‑01 · 18 декабря 2026 года, от `ba846be`

[Авторский комплект](fx01/Aster-FX-01.zip) сохранён целиком. Внутри находятся исходники атласа `source/bake.mjs`, генератор гильз и патронов `kit/brass/generate.mjs`, выпечка `source/heat_baker.gd` и `source/check_masks.gd`, два интерактивных просмотра HTML, контрольный MP4 и изолированные проверки. См. [происхождение](fx01/SOURCES.md) и [лицензию шрифта в просмотре](fx01/Barlow-OFL.txt). Для запуска распаковывать отдельно от индексируемых каталогов игры. В [игровых файлах](../assets/fx01/) оставлены пять GLB, атлас, код и 11 масок из текущих GLB. Целый патрон закрытого магазина автомата остался только в исходном комплекте. [Процедура и результаты](../docs/FX_01.md).

Каталог исходников. Действующий художественный комплект, визуальный стандарт и статусы описаны в [GRAPHICS.md](../docs/GRAPHICS.md).

Действующую карту собирают [скрипты местности](../scripts/terrain.gd), [укреплений](../scripts/structure.gd) и [технического двора](../scripts/base_extension.gd). Орбитальная сцена главного меню описана в [реестре menu_orbit](menu_orbit/README.md). Материалы отдельного прохода Environment Revision 01 доступны в [историческом коммите](https://github.com/Auramel/outpost-aster/tree/06ae70b2351a13360297718e22d5a9ee4efa842d/art_source).

## Красный каньон

### Карта R5

16 декабря 2026 года, исходный срез `07646a36`. В [редактируемой сцене R5](maps/red-canyon/R5/Outpost-R5.blend) сохранён полный авторский комплект Blender. Игровой экспорт использует три обновлённых участка на основе R4. Замена содержит 37 визуальных мешей, четыре светильника склада и 19 форм коллизии. В двух основных файлах крепости убраны заменённые объекты и старый склад. Динамические секции, долина, улей, исходные светильники и привязки игровых мест используют действующие ресурсы. `art_source/.gdignore` исключает Blender-исходники из импорта Godot. [Экспорт R5](maps/red-canyon/r5_delta.py) · [Игровые ресурсы](../assets/art/models/red_canyon).

Сохранённая сцена занимает 80,34 МиБ после перекомпрессии Zstandard. Распакованный поток совпадает с исходным `.blend` из архива. Для повторной упаковки сохраните сцену в Blender с компрессией и прогоните `zstd -dc saved.blend | zstd -15 --long=24 -c > Outpost-R5.blend` в отдельном каталоге. Готовый файл открывается в Blender 5.3.1.

Для повторной подготовки укажите в `r4_input` и `r5_input` каталоги с содержимым исходных архивов соответствующих версий. R5 требует оба `Red-Canyon-*.glb` и `Changes-from-R4.json`. Запускайте команды из корня проекта.

```sh
aster_map_src=art_source/maps/red-canyon
aster_r4_runtime=.tools/tmp/red-canyon-r5/baseline
aster_r5_runtime=.tools/tmp/red-canyon-r5/export
mkdir -p "$aster_r4_runtime"
python3 "$aster_map_src/r4_base.py" "$r4_input" "$aster_r4_runtime"
python3 "$aster_map_src/r4_collision.py" "$r4_input" "$aster_r4_runtime/fortress_collision.glb"
python3 "$aster_map_src/r5_delta.py" "$r5_input" "$aster_r4_runtime" "$aster_r5_runtime"
```

С 18 декабря 2026 года (от `4154564`) `r5_delta.py` вызывает [обработку командного пункта](maps/red-canyon/command_headroom.py). Она меняет высоту потолка, остекление и выход на палубу дронов в игровых мешах и коллизиях, использует рамку основного входа и перемещает потолочные светильники. Исходная сцена Blender R5 сохранена в авторском виде. После переноса файлов и импорта в Godot обновите отсечение командой `"$GODOT" --headless --path . --script tests/fortress_occlusion.gd -- --bake` и проверьте той же командой без `-- --bake`.

С 18 декабря 2026 года (от `724117e`) [первый экспорт](maps/red-canyon/r4_base.py) сохраняет исходные координаты установок в `baseline/Positions.json`. После коррекции КП [сборщик R5](maps/red-canyon/r5_delta.py) вызывает [перенос опор](maps/red-canyon/wall_sockets.py). Он перемещает пятаки и маркировку вместе с коллизиями, оставляет координаты атаки стен в `wall_contact_m` и задаёт центр понижения перед левой Т‑2. Передавать нужно исходную базу R4, чтобы перенос применялся один раз.

**18 декабря 2026 года, от `5b71910c`.** Конечная стадия `finish_decks` в [wall_sockets.py](maps/red-canyon/wall_sockets.py) делит исходную позицию над воротами между `STINGER_01` и `STINGER_04` и записывает 24 позиции. Входной файл R4 содержит прежние 23. Пятаки, кольца разметки и коллизии устанавливаются по одним координатам. [Сборка верхних площадок](maps/red-canyon/fortress_decks.py) использует секцию парапета `Outwork01` с родными материалами, крепежом и накладками. Линии огня оставлены у передних кромок главной стены, над воротами, на западной галерее и палубе дронов. Под каждым надвратным стволом панель понижена до 13 см на участке шириной 1,40 м. [Проверка попаданий](../tests/hit_contacts.gd) подтверждает перекрёстный огонь по таранам на Z = 43 м. Физические поверхности останавливают пули по высоте панелей. Дополнительная защита от падения действует только на оператора, а у разрушаемых секций включается вместе с опорой.

На месте шести маршей в КП сохранена верхняя площадка `CommandLanding` с поворотом ограждения. Пять `RouteLamp`, тумбы и наклонные барьеры этих маршей исключаются при сборке. [Обработка проёмов](maps/red-canyon/command_headroom.py) поднимает низ перекрытия, балки и световые полосы на пути от лифта в зал, корректирует обе двери по уровню настила. Для рамы лифта использованы профили и световые направляющие зала. [Проверка проходов и стрельбы](../tests/red_canyon_access.gd) · [Свет](../tests/red_canyon_lights.gd) · [Опоры и прострел](../tests/wall_sockets.gd).

Повторить только последний этап можно на игровых ресурсах коммита `5b71910c`. В `previous` укажите каталог `red_canyon` с пятью исходными GLB и `Positions.json` этой версии. Запустите `python3 art_source/maps/red-canyon/wall_sockets.py "$previous" "$aster_r5_runtime"`. Этот вариант проверен по совпадению файлов. Полный цикл от авторских архивов R4 и R5 в этом проходе не запускался.

В `assets/art/models/red_canyon` переносятся вместе `Positions.json`, `fortress_sections.glb`, `fortress_static.glb`, `fortress_collision.glb`, `fortress_r5.glb` и `fortress_r5_collision.glb`. Имена форм R5 остаются такими же, как в манифесте. Для файла коллизий R5 в Godot отключены генерация LOD, касательные, теневые меши и компрессия, чтобы сохранить физические поверхности. [Сборка крепости](../scripts/canyon_fortress.gd) · [Параметры импорта формы](../assets/art/models/red_canyon/fortress_r5_collision.glb.import) · [Варианты склада](../scripts/red_canyon_depot.gd).

### База R4

16 декабря 2026 года, исходный срез `07646a36`. В [редактируемой сцене](maps/red-canyon/R4/Outpost-R4.blend) оставлены конструкции базы, их коллизии, свет, камеры, игровые позиции и отключаемая демонстрационная коллекция. Из сцены исключены долина, улей, их коллизии и метки гнёзд. Текстуры упакованы. В исходном игровом экспорте R4 было 76 неподвижных мешей, 13 отдельных секций и 19 дополнительных источников света. Установки и створки собирает игра.

Для повторного экспорта укажите в `r4_input` каталог распакованного `Outpost-Aster-Red-Canyon-R4.zip` с двумя GLB и Positions.json. Команды запускаются из корня проекта. Маркеры задаются в игровых метрах. [Сборка](../scripts/outpost.gd).

```sh
aster_map_src=art_source/maps/red-canyon
aster_map_out=assets/art/models/red_canyon
python3 "$aster_map_src/r4_base.py" "$r4_input" "$aster_map_out"
python3 "$aster_map_src/r4_collision.py" "$r4_input" "$aster_map_out/fortress_collision.glb"
cp "$r4_input/Positions.json" "$aster_map_out/Positions.json"
```

### Исходный комплект от 12 декабря

Пакет Red Canyon Floodlights от 12 декабря 2026 года интегрирован на исходном коммите `07646a36`. Архив пользователя содержит редактируемую сцену, исходный экспорт, сценарии авторской сборки и контрольные ракурсы. В проекте сохранены сцена, экспорт, данные `Source/` и референсы фасада, долины, улья и света. `art_source/.gdignore` исключает исходный комплект из импорта Godot. [Сцена Blender](maps/red-canyon/Canyon.blend) · [Исходный GLB](maps/red-canyon/Canyon.glb) · [Паспорт архива](maps/red-canyon/START.md) · [Референсы](maps/red-canyon/Renders)

Идентификаторы SHA‑256 исходных файлов:

| Файл | SHA‑256 |
| --- | --- |
| `Canyon.blend` | `15a41ecac1f786e271a409a3437775d459ddc5d752b483e3b10903a7998024b1` |
| `Canyon.glb` | `65684f647a8e7d7164456bd6f21d793d52620e107f39bd4ee7a599fe58e8df30` |

Фасады, кровли, рельеф, скалы и улей размещены в одном масштабе 0,52. Начало игрового мира смещено на `(4.16, 0, 4.096)`, чтобы центр авторского въезда оказался на оси `X = 0`. Авторские материалы и цвета вершин сохранены. Локальные правки по меткам меняют заданные проёмы, настилы, башню и тыловые фасады при сегментном экспорте. Игровые сцены отдельно подключают створки, разрушаемые стены, рабочие экраны и установки. Динамическая осада использует авторские устья и гнёзда. Уровень корректирует траектории по проходимости реальных склонов и камней. [Игровые ресурсы](../assets/art/models/red_canyon/) · [Требования к карте](../docs/GRAPHICS.md)

Команды ниже воспроизводят комплект от 12 декабря в отдельном каталоге. Версию крепости R4 создают команды предыдущего раздела. Сравнить подготовленный экспорт с действующими ресурсами можно в `.tools`.

```sh
aster_map_src=art_source/maps/red-canyon
aster_map_out=.tools/red-canyon-export
python3 "$aster_map_src/canyon_segments.py" "$aster_map_src/Canyon.glb" "$aster_map_out"
python3 "$aster_map_src/canyon_clinic.py" "$aster_map_src/Canyon.glb" "$aster_map_out/medical_booth.glb"
python3 "$aster_map_src/gate_leaves.py" "$aster_map_src/Canyon.glb" "$aster_map_out/gate_leaves.glb"
python3 "$aster_map_src/authored_valley.py" "$aster_map_src" "$aster_map_out"
python3 "$aster_map_src/author_navigation.py" "$aster_map_src" "$aster_map_out/authored_routes.tres"
python3 "$aster_map_src/extract_floodlights.py" "$aster_map_src/Canyon.glb" "$aster_map_out/floodlights.glb"
blender --background "$aster_map_src/Canyon.blend" --disable-autoexec --python-exit-code 1 \
  --python "$aster_map_src/extract_practicals.py" -- "$aster_map_out/night_practicals.tres"
```

## Blender-пакет приоритета 1

Редактируемый исходник `priority_1/priority_1.blend` содержит 83 исходных меша исторического прохода в коллекциях Turrets, Beetles, Carbine и Fortifications и упакованные карты контактного AO. Прежние GLB остались исходными сетками. Для первого прохода Blender запёк AO по второму UV-каналу. Повторяемые карты цвета, normal и roughness остаются на первом UV. Состав и единицы модели проверены перед заменой. Дневная и ночная проверка в Godot описана в [графической спецификации](../docs/GRAPHICS.md).

Экспортировать из сохранённого Blender-исходника можно в отдельный каталог для проверки.

```sh
blender -b --python-exit-code 1 --python art_source/priority_1/bake_contact.py -- \
  --blend art_source/priority_1/priority_1.blend --export-dir .tools/priority_1-export
```

Импорт `--legacy-dir assets/art/models` повторяет миграцию старого GLB и первичное запекание. Для обычных художественных правок открыть уже сохранённый `.blend` и экспортировать из него. В актуальном экспорте из этого пакета осталось 82 GLB. Исторический корпус скалолаза сохранён в агрегатном .blend, но исключён из списка экспортируемых моделей. В игровом каталоге `assets/art/models/priority_1/` AO встроен в GLB. Для этих файлов Godot должен сохранять встроенное изображение и генерировать LOD. Отдельная эталонная сборка «Жала» сохранена в каталоге `stinger/`.

## Автомат «Астер‑02»

Вариант от 12 декабря 2026 года интегрирован на исходном коммите `31bd868` с местными изменениями ночного освещения. Редактируемый оригинал с модификаторами и студийным светом подготовлен в Blender 4.3.2. Утверждённый ракурс, происхождение материалов и инструменты экспорта хранятся рядом с ним. [Blender](carbine/aster-02/Aster-02.blend) · [Эталон](carbine/aster-02/Aster-02.png) · [Паспорт комплекта](carbine/aster-02/README.txt) · [Скрипты](carbine/aster-02/Export).

Игровой GLB использует 176 488 треугольников исходного статического экспорта. Исходное разделение на `Body`, `Magazine` и `Bolt` переносит треугольники между частями и сохраняет их позиции, нормали, UV и тангенты. Два материала ссылаются на три встроенных PNG-атласа 4096×2048. PNG совпадают побайтно с архивным экспортом. Карта цвета читается в sRGB, normal и ORM — в линейном пространстве. Студийная HDRI относится к Blender-сцене. В Godot для всех трёх частей применяется один масштаб 1,54 и поворот −90° вокруг Y. [Игровой GLB](../assets/art/models/aster-02/carbine.glb) · [Привязки Godot](../scripts/carbine_model.gd).

Для контрольного экспорта из корня проекта нужны Blender 4.3.2 и Python 3 с NumPy и Pillow. `collect.py` сохраняет развёрнутую геометрию и состав исходных Blender-объектов. `partition.py` использует эти данные для выделения анимируемых частей из статического GLB.

```sh
asset_dir="$PWD/art_source/carbine/aster-02"
blender="/Applications/Blender.app/Contents/MacOS/Blender"
mkdir -p "$PWD/.tools/tmp"
export_dir="$(mktemp -d "$PWD/.tools/tmp/aster-02.XXXXXX")"

python3 "$asset_dir/Export/export.py" --blender "$blender" \
  --source "$asset_dir/Aster-02.blend" --out "$export_dir/base.glb"
"$blender" -b "$asset_dir/Aster-02.blend" -t 4 --python-exit-code 1 \
  --python "$asset_dir/Export/collect.py" -- "$export_dir"
"$blender" -b -t 4 --python-exit-code 1 --python "$asset_dir/Export/partition.py" -- \
  "$export_dir/base.glb" "$export_dir" "$export_dir/carbine.glb"
```

Для побайтного сохранения карт используйте в последней команде оригинальный `Aster-02.glb` из входного архива вместо вновь экспортированного `base.glb`. Повторный экспорт создаёт карты из процедурных материалов. Сверка формы и размещения частей выполняется в игровой сцене.

### Оформление рангов «Астер‑02»

**19 декабря 2026 года, от `92fb741`.** [Боковой дальномер](carbine/aster-02/tuning/art/Aster-02-Range.blend) содержит пять накопительных узлов. Для переэкспорта достаточно текущей сцены и команды `prepare.py` ниже в Blender 5.3.1. [Скрипт подготовки](carbine/aster-02/tuning/export/runtime_parts.py) считывает габариты шрифтовых объектов из авторского Blender-файла, удаляет соответствующие оболочки из игрового тюнинга и привязывает новые узлы к исходному атласу. Оригиналы с надписями сохранены как исходники. Четыре крепежа `Disc.140–151` перенесены с корпуса на магазин.

[Генератор](carbine/aster-02/tuning/export/rangefinder.py) позволяет заново получить исходную версию дальномера в отдельной временной папке. Переменные `kit` и `export_dir` соответствуют команде подготовки.

```sh
"$blender" -b --factory-startup --python-exit-code 1 --python "$kit/export/rangefinder.py" -- "$export_dir/Aster-02-Range.blend"
```

17 декабря 2026 года, исходный срез `9fc39c3`. Из авторского комплекта `Aster-02-Tuning-Codex.zip` сохранены [Blender 4.3.2](carbine/aster-02/tuning/art/Aster-02-Ranks.blend), [обменный GLB](carbine/aster-02/tuning/Aster-02-Layers.glb), [PNG и образец интерфейса](carbine/aster-02/tuning/reference), [инструменты экспорта](carbine/aster-02/tuning/export). Оформление создано для «Форпоста Астер». Студийное освещение `studio.exr` принадлежит Greg Zaal, Poly Haven, CC0. Шрифт Barlow Condensed Bold принадлежит The Barlow Project Authors, [SIL OFL 1.1](carbine/aster-02/tuning/art/OFL.txt). Управление рангами в Blender находится в свойствах объекта `00   /   RANKS`. Синяя заливка на старых рендерах исключена из игрового экспорта.

После подготовки основы из предыдущего раздела выполните из корня проекта следующие команды. Для точного повтора с неизменённой основой можно передать текущий игровой `carbine.glb` первым аргументом вместо промежуточного файла. Выводите результат в отдельную временную папку.

```sh
kit="$PWD/art_source/carbine/aster-02/tuning"
"$blender" -b -t 4 --python-exit-code 1 --python "$kit/export/prepare.py" -- \
  "$export_dir/carbine.glb" "$kit/Aster-02-Layers.glb" "$export_dir"
```

[Подготовка](carbine/aster-02/tuning/export/prepare.py) использует NumPy из Blender и [общий упаковщик](carbine/aster-02/Export/partition.py). После изменения авторской сцены сначала запустите `python3 "$kit/export/export.py" --blender "$blender" --out "$export_dir/layers.glb"` с NumPy и Pillow. Передайте результат вторым аргументом подготовки. Для воспроизведения исходных карт используйте приложенный обменный GLB. Перед заменой [игровых файлов](../assets/art/models/aster-02) проверьте оба результата и диапазоны видимости. Импортируйте в Godot 4.7.2 и запустите [проверку в сцене](../tests/aster02.gd).

В `carbine.glb` две связанные детали из 824 треугольников вынесены из корпуса в `OpenTrim`. Всего на нулевом ранге остаются 176 488 треугольников. В `tuning.glb` осталось 203 308 треугольников. Из 211 091 исходного треугольника исключены 32 475 треугольников надписей и добавлены 24 692 треугольника дальномера. У сохранённых деталей неизменны UV, нормали, тангенты и три встроенных атласа 2048×2048. Цвет читается в sRGB, normal и ORM в линейном пространстве. Уникальной развёртки UV2 и запечённого AO у добавок нет. Имя `Accuracy_R3_Until3` обозначает деталь только для ранга 3. Без суффикса `Until` деталь остаётся до максимума включительно. Объединение ведётся по ветке, интервалу и материалу. Деталь скрывается под полностью закрывающей её оболочкой той же ветки. Исключения для сменной отделки окна заданы отдельно. Общая трансформация накладок совпадает с основой, из смещения подвижных накладок один раз вычтена позиция узла магазина.

## Т‑1 «Молотилка» v2

`turrets/t1_v2/T1-Molotilka.blend` — редактируемый исходник из утверждённого комплекта `T1-Molotilka-3D-v2.zip`. Он открывается с базовой комплектацией. Пользовательские свойства объекта «Уровни тюнинга» переключают ветки. `T1-max.glb` — обменный экспорт комплекта, из которого собирается игровой GLB. Базовые меши в нём совпадают с `T1-base.glb`.

Экспортёр переносит исходные вершины и нормали в локальные координаты игровых узлов, объединяет поверхности по материалу и порогу ранга и разворачивает UV для повторяемых карт. Для окрашенной стали он использует карты Blue Metal Plate (Rob Tuytel, Poly Haven, CC0) из проекта. Координаты вспышек в GLB отмечены на обоих стволах для базового среза и обтекателя пятого ранга урона. [Источник карт](https://polyhaven.com/a/blue_metal_plate)

```sh
python3 art_source/turrets/t1_v2/export_thresher_v2.py \
  art_source/turrets/t1_v2/T1-max.glb assets/art/models/turrets/thresher_v2.glb \
  --materials assets/art/materials/fortification
godot --headless --editor --path . --import
godot --headless --path . --script res://tests/turret_art.gd -- --family 1
```

Для обработки карт экспортёр использует `sips` в macOS. В архивном комплекте записана сверка с `f9f52a7`. Интеграция выполнена на `b3b74887a2ef013b271428295e93f2b09a3a07c7` с местными правками.

## Т‑2 «Жало»

`turrets/t2_zhalo/T2-Zhalo.blend` — редактируемый исходник утверждённого комплекта `T2-Zhalo-3D.zip`. Ранги задаются пользовательскими свойствами объекта «Уровни тюнинга». `T2-variants.glb` содержит все детали комплекта и совпадает со встроенной моделью `T2-Viewer.html` из архива.

Экспортёр переносит геометрию в локальные координаты основания, поворотного корпуса, узла подъёма и каретки отдачи. Он объединяет поверхности по материалу и условию видимости. Для четырёх металлических материалов использованы повторяемые UV и карты Blue Metal Plate из материалов укреплений. Маркировка и голубая кассета AP сохраняют цвета комплекта. [Источник карт](https://polyhaven.com/a/blue_metal_plate)

```sh
python3 art_source/turrets/t2_zhalo/export_stinger_zhalo.py \
  art_source/turrets/t2_zhalo/T2-variants.glb assets/art/models/turrets/stinger_zhalo.glb \
  --materials assets/art/materials/fortification
godot --headless --editor --path . --import
godot --headless --path . --script res://tests/turret_art.gd -- --family 2
```

Экспортёр использует общие операции обработки GLB и `sips` из экспортёра Т‑1 v2. README комплекта указывает ревизию сверки `f9f52a7`. Интеграция выполнена на `b3b74887a2ef013b271428295e93f2b09a3a07c7` с местными правками.

## Т‑3 «Стрекоза»

`turrets/t3_strekoza/T3-Strekoza.blend` — редактируемый исходник утверждённого комплекта `T3-Strekoza-3D.zip`, созданного по `references/turrets/T-3.png`. Ранги задаются пользовательскими свойствами объекта «Уровни тюнинга». `T3-variants.glb` содержит все детали комплекта и побайтно совпадает с моделью внутри `T3-Viewer.html`. Базовый и полный экспорт комплекта совпадают с выборками из `T3-variants.glb` по правилам просмотрщика.

Игровой экспорт `assets/art/models/turrets/dragonfly_strekoza.glb` объединяет 413 исходных деталей в 36 мешей с 85 поверхностями по материалу, узлу и условию видимости. Девять PBR-материалов и эмиссия сохранены из комплекта. Экспортёр переносит геометрию в местные координаты основания, поворотного корпуса, магазина и гондол и ставит четыре маркера по центрам передних колец стволов. При импорте в Godot включено создание LOD и теневых мешей. Ревизия сверки архивного комплекта `f9f52a746013c1f91b2a0d55afff500ad972d3e9`. Интеграция от 3 декабря 2026 года выполнена на `89ee30e4170ecc6bd3a1b455539f5d76c4939abd`.

```sh
python3 art_source/turrets/t3_strekoza/export_dragonfly_strekoza.py \
  art_source/turrets/t3_strekoza/T3-variants.glb assets/art/models/turrets/dragonfly_strekoza.glb
godot --headless --editor --path . --import
godot --headless --path . --script res://tests/turret_art.gd -- --family 3
```

## Т‑4 «Бульба»

`turrets/t4_bulba/T4-Bulba.blend` — редактируемый исходник утверждённого комплекта `T4-Bulba-3D.zip` по `references/turrets/T-4.png`. Ранги задаются пользовательскими свойствами объекта «Уровни тюнинга». `T4-variants.glb` содержит все детали комплекта и побайтно совпадает с моделью внутри `T4-Viewer.html`.

Игровой экспорт `assets/art/models/turrets/bulba_t4.glb` объединяет 327 исходных деталей в 32 меша с 71 поверхностью по материалу, подвижному узлу и условию видимости. Девять PBR-материалов и эмиссия сохранены из комплекта. Экспортёр переносит детали в локальные координаты основания, поворотного корпуса и каретки, сохраняет масштаб 0,43 и разворачивает геометрию на 180° вокруг вертикали. Экспорт также сохраняет ось цапф и двенадцать центров передних колец для эффектов. При импорте в Godot включено создание LOD и теневых мешей. Ревизия сверки архивного комплекта `f9f52a7`. Интеграция от 3 декабря 2026 года выполнена на `3a42008ab0c6f96814f9e51b0873a067c07ec6c6`.

```sh
python3 art_source/turrets/t4_bulba/export_bulba_t4.py \
  art_source/turrets/t4_bulba/T4-variants.glb assets/art/models/turrets/bulba_t4.glb
godot --headless --editor --path . --import
godot --headless --path . --script res://tests/turret_art.gd -- --family 4
```

## Т‑5 «Дредноут» v2

`turrets/t5_dreadnought/T5-Dreadnought.blend` — редактируемый исходник комплекта `T5-Dreadnought-3D-v2.zip` по `references/turrets/T-5.png`. Ранги задаются пользовательскими свойствами объекта «Уровни тюнинга». Из `T5-base.glb` берётся постоянная геометрия. Из `T5-max.glb`, который совпадает со встроенной моделью `T5-Viewer-v2.html`, берутся накопительные детали всех четырёх веток.

Игровой экспорт `assets/art/models/turrets/dreadnought_t5.glb` объединяет 559 исходных деталей в 30 мешей с 73 поверхностями по материалу, подвижному узлу и порогу ранга. Сохранены восемь PBR-материалов и эмиссия комплекта. Экспорт сохраняет масштаб 1:1 и переводит геометрию в местные координаты погона, каземата, люльки и каретки отдачи. При импорте в Godot включено создание LOD и теневых мешей. Ревизия сверки архивного комплекта `f9f52a7`. Интеграция от 3 декабря 2026 года выполнена на `c1f75684072f804e2ae9d69e2e3eb242f9e95adf`.

```sh
python3 art_source/turrets/t5_dreadnought/export_dreadnought_t5.py \
  art_source/turrets/t5_dreadnought/T5-base.glb art_source/turrets/t5_dreadnought/T5-max.glb \
  assets/art/models/turrets/dreadnought_t5.glb
godot --headless --editor --path . --import
godot --headless --path . --script res://tests/turret_art.gd -- --family 5
```

## Пять корабельных семейств турелей

Модели из комплекта Outpost-Aster-Turrets-Codex обновлены 3 декабря 2026 года. Цветные ориентиры лежат в `references/turrets/`, приложенные листы базовой комплектации — в `references/turrets/model-sheets/`. Листы использовались для разбора объёма. Геометрия, разметка и запечённые карты сделаны для «Форпоста Астер». Материалы используют существующий слой Blue Metal Plate (Rob Tuytel, Poly Haven, CC0). [Лицензированный источник микрофактуры](https://polyhaven.com/a/blue_metal_plate).

Предыдущие корабельные варианты Т‑1–Т‑5 хранятся в `assets/art/models/turrets/fleet/`. Действующие игровые экспорты перечислены в разделах семейств выше.

Исходники Blender 5.3.0 лежат в `art_source/turrets/fleet/`. Коллекция `Editable design` хранит геометрию, модификаторы и материалы. Коллекции `Rank 0`–`Rank 5` в `Assembled baked variants` хранят игровые меши, оси наведения, отката и точки выстрела. Смешанные варианты собираются из деталей разных рангов. Архивные сборки Т‑1 и игровые ресурсы стройки, повреждений и специальных боеприпасов сохранены.

Корабельный файл Т‑5 содержит общую для всех рангов деталь `dreadnought_cradle`. У неё родитель `Elevation`. Наклоняемые направляющие остаются на оси тангажа, а `dreadnought_barrels` и его ранги входят в группу `Recoil`.

`fleet_geometry.py` задаёт имена компонентов и общие сборочные примитивы. Каждый набор трёхмерных профилей вынесен в `fleet_<имя>.py`, материалы — в `fleet_coatings.py`. Экспортёр заново разворачивает сетки, переносит фаски в нормали и запекает карты. Основные PNG лежат в `fleet/textures/<имя>/` и упакованы в соответствующий GLB и Blender-исходник. Имена для экспорта в порядке Т‑1–Т‑5 — `thresher`, `stinger`, `dragonfly`, `bulba`, `dreadnought`.

```sh
blender -b -t 4 --python-exit-code 1 --python art_source/turrets/fleet_export.py -- \
  thresher --out .tools/tmp/turret-remodel/thresher
godot --headless --editor --path . --import
godot --headless --path . --script res://tests/turret_art.gd -- --automated
```

Из каталога экспорта перенесите одноимённый GLB в `assets/art/models/turrets/fleet/`, Blender-исходник в `art_source/turrets/fleet/`, четыре PNG `Stinger_*.png` в каталог карт семейства, а `Fleet_DetailMask.png` в `assets/art/materials/fleet/<имя>_detail_mask.png`. Повторный импорт Godot читает цвет, normal, ORM, эмиссию и маску из этих ресурсов. [Отчёт о новых моделях](../docs/TURRET_REMODEL_REPORT.md)

## Противники

Девять редактируемых `.blend` лежат в `fauna/models/`. Коллекция **Assembled specimen** показывает игровые меши с PBR-картами. **Assembled high-poly** показывает исходные анатомические секции с материалами Blender. Группы **High-poly anatomy** и **Game export cages** содержат раздельные модули. Позиции узлов сборки совпадают с локальными креплениями в Godot, включая оси крыльев, хвост и чашу катапульты. Игровые ресурсы загружаются из `assets/art/models/fauna/`.

Вариант от 12 декабря 2026 года из пакета Aster-Fauna-Godot, подготовленного на `87ee167` и установленного на `19e5187`. Все девять исходников открыты в Blender 5.3.1 с упакованными картами цвета, нормалей и ORM. Восемь рисунков находятся в `references/beetles/`. Для сверхтанка использован рисунок танка. Новые сетки и карты созданы в проекте, сторонние наборы моделей и текстур не добавлялись.

Профили для обычного жука заданы в `fauna/runner.py`, для танков в `armour.py`, для Тарана и Катапульты в `siege.py`, для Летуна и Камикадзе в `wings.py`, для Стрелка и Транспортировщика в `special.py`. Раскладка узлов и общие элементы хранятся в `design.py`. Модуль `atlas.py` содержит только необходимые фауне операции Blender с сетками и атласами. `anatomy.py` соединяет их в непрерывные поверхности с опорными гребнями, суставами и перекрывающимися пластинами. `materials.py` хранит палитры и карты вен перепонки. `baking.py` разворачивает игровые секции, запекает базовый цвет, нормали и ORM и экспортирует GLB. Для хитина металлический канал нулевой, глаза используют отражение. В Blender камеры позволяют сравнить три ракурса; режим `--clay` показывает нейтральную геометрию.

```sh
blender -b -t 4 --python-exit-code 1 --python art_source/fauna/build.py -- \
  ground --out .tools/fauna/ground
blender -b -t 4 --python-exit-code 1 --python art_source/fauna/build.py -- \
  ground --out .tools/fauna/clay --clay --views three-quarter profile rear
```

Имена ресурсов `ground`, `flyer`, `catapult`, `kamikaze`, `ram`, `shooter`, `tank`, `transporter`, `super_tank`. Команда проверена с Blender 4.3.2. Переносите `<вид>.glb` с отдельными модулями в `assets/art/models/fauna/` и `<вид>.blend` в `art_source/fauna/models/`. Файл `<вид>-preview.glb` содержит статическую позу для просмотра. В игре позу и анимацию задаёт Godot. Атлас организма по умолчанию 2048². Крылья трёх летающих семейств используют общий материал перепонки с картами 1024×512. В Godot включены импортные LOD, теневой меш и сжатие встроенных карт Basis Universal. Исходные материалы остаются упакованы в `.blend`, старые GLB сохранены отдельно от нового каталога.

```sh
"$GODOT" --headless --path . --script res://tests/fauna_art.gd -- --automated
"$GODOT" --path . --windowed --resolution 1720x720 --script res://tests/fauna_art.gd -- \
  --automated --capture-dir .tools/fauna/night --night
```

Без погодного флага снимается светлая ночь. `--night` использует штатный фонарик игрока на камере. `--storm` снимает переживших бурю летунов на земле. Для общего боя с 120 жуками `tests/render_probe.gd` принимает `--mixed-beetles --all-turret-upgrades`. При замере используются штатные укрепления, позиции турелей и ландшафт. Смешанный сценарий стартует с полными парками дронов и КСМ.

### Источники прежних ресурсов

Прежние меши жуков и старые генераторы `build_models.py`, `build_special_beetles.py` и `bake_chitin.py` сохранены. Действующий комплект фауны описан в разделе «Противники» выше.

В игре используются оригинальные модели glTF из `assets/art/models` и материалы из `assets/art/materials`. Геометрия оружия, базы, турелей и жуков собрана специально для проекта. Импортированные меши используются как визуальные узлы над существующей физикой, а модель каждой турели разделена на основание, поворотный блок и наклоняемое оружие. В Godot включены упрощённые уровни детализации мешей. Для фактур используются карты нормалей, мип-уровни и VRAM-сжатие.

Карабин собран из корпуса со сквозным прикладом и открытым прицелом, съёмного магазина и двух отдельных рук. Верхняя и нижняя части цевья разнесены и оставляют видимым кожух ствола. Для корпуса используются карты сатинированной стали и полимера, для меток и прицела применяется холодное свечение. У жука отдельные меши для опорных лап, хватательных конечностей и двух частей хвоста.

`python3 art_source/build_models.py` повторно собирает базовые модели. Команда `python3 art_source/build_fortifications.py` запекает фасад, консольный выступ для Т-2, госпиталь, детали Т-5 «Дредноут», открытые ящики, слои патронов, повреждения Т-1 и гнёзда. Команда `python3 art_source/build_turret_family.py` воспроизводит прежние сетки Т‑1–Т‑4 для архивного пакета. Скрипт `art_source/bake_textures.gd` запекает атласы материалов и дневную панораму. Для запекания текстур каньона передайте исходный атлас:

```sh
"/Applications/Godot.app/Contents/MacOS/Godot" --headless --path . \
  --script res://art_source/bake_textures.gd -- --canyon-atlas /путь/к/атласу.png
```

### Историческая модель Т‑2 «Жало» при полном тюнинге

Эталон собран в Blender 5.3. Файл `stinger/stinger_max.blend` содержит редактируемую коллекцию high-poly, игровую сборку с точками наведения и упакованный атлас 4K. Чтобы воспроизвести GLB и студийные ракурсы, выполните `blender --background --python art_source/stinger/bake.py -- --output .tools/stinger/export` из корня проекта. Файл `assets/art/models/stinger_max.glb` относится к прежнему проходу. Текущая Т‑2 использует `stinger_zhalo.glb` из утверждённого комплекта «Жало».

## Промпты для встроенного ImageGen

### Каньон и укрепления

Команда `--canyon-atlas` у `bake_textures.gd` запекает четыре бесшовные фактуры с картами цвета, нормалей и шероховатости. Файлы `canyon_*` сохраняются в `assets/art/materials`. Средние скальные гряды имеют коллизию на базе видимой формы. Для дальнего хребта используются те же три модели в пакетах без физики. Поверхность долины и высоты появления жуков берутся из одной сетки рельефа.

> Use case: photorealistic-natural. Asset type: square four-material albedo atlas for the original game Outpost Aster. Fill four exactly square full-bleed quadrants meeting at the exact image center, no separators. Top left: sun-bleached pale beige packed canyon grit, weathered sandy mineral ground, small embedded angular pebbles and subtle ripples, even light. Top right: close orthographic face of Mojave-style eroded sedimentary rock, ochre-tan and dust-gray layers with hairline horizontal seams and irregular narrow vertical runnels, tiny granular pores, low to medium contrast. Bottom left: mottled cool gray poured military concrete, dust-lightened aggregate with very faint vertical streaks, pores and restrained chips at the grain scale. Bottom right: weathered blue-gray painted structural steel, slight amber mineral dust in creases, subdued fine silvery abrasions, flaking dark paint in modest speckling. PBR diffuse samples viewed straight on under perfectly flat diffuse light, no objects, no panel or paving seams, no sky, no typography, no perspective, no borders, no baked cast shadows. Photographic detail with consistent scale and palette.

### Сплав для оборудования

Команда `--field-atlas /путь/к/атласу.png` берёт нижний правый квадрат атласа и запекает `field_alloy.jpg` и `field_alloy_normal.png`.

> Use case: photorealistic-natural. Asset type: pure square PBR base-color texture atlas for an original first-person science-fiction desert defense video game. Compose exactly four square texture tiles filling their quadrants, splitting straight in the center, no borders or grid lines. Top left: an orthographic surface sample of packed warm pale sandstone sand, fine ripple striations, abrasion streaks, irregular subtle gravel, matte sun-bleached ochre and cream, no dunes or objects, low contrast. Top right: an orthographic close flat view of sedimentary cliff, distinctly horizontal thin fractured tan sandstone ledges and dark brown compressed seams, natural sharp abrasion, subtly muted honey beige. Bottom left: orthographic porous medium gray military precast concrete, warm gray aggregate, dusty pores and restrained vertical mineral run-off, slight fine grime, no panel seams. Bottom right: orthographic dark gray worn manganese steel, restrained fine brushed texture, abrasion, sparse irregular medium silver scratches, orange mineral dust in pores, uniform medium-dark gray, no panels no bolts. Photoreal actual material, flat diffuse albedo, no lighting gradients, ambient occlusion only in finest crevices, full-bleed physically-based textures. No labels, text, composition elements, perspective, strong shadows, background, object props, or large features. Tiles intended for PBR repeat sampling in game.

### Дневная панорама

Встроенный ImageGen, файл в проекте `assets/art/materials/day_panorama.jpg`. Чтобы запечь 2:1-панораму повторно, передайте скрипту `bake_textures.gd` один аргумент с исходным PNG.

> Use case: photorealistic-natural. Asset type: original 2:1 equirectangular panorama sky texture for a modern-looking first-person sci-fi game in a dry desert canyon. Render ONLY the sky and aerial haze, without terrain or objects, as a full 360-degree long-latitude panorama. Bright dusty afternoon, clear muted cerulean-blue zenith, several long irregular very soft white cloud streaks and thin high wisps, progressively pale blue and warm ivory dust haze towards the thin horizontal horizon at vertical midpoint. Below the midpoint is warm flat sandy aerial haze. No sun disk, no burning objects, no mountains, buildings, characters, typography or borders. Left and right edges should match for a subtle wrap seam. Use realistic outdoor color, neutral white balanced cinematic day, bright enough for a desert battle, natural soft lighting.


### Сталь, краска, полимер и бетон

Атлас создан встроенным ImageGen. Запекание через `bake_textures.gd -- --workshop-atlas /путь/к/атласу.png` создаёт цветовые карты, нормали и шероховатость для материалов `parkerized`, `painted`, `polymer` и `armory`. Карты сохраняются в `assets/art/materials`.

> Use case: photorealistic-natural. Asset type: production albedo texture atlas for an original grounded post-apocalyptic science fiction first-person game, used at arm's length. Perfect 2x2 grid with edges meeting at the exact center. Each tile is a continuous 100 percent full-bleed flat orthographic material surface photographed with even cross-polarized light. Top-left: charcoal blue-black parkerized bare steel typical of decades-old industrial machinery, fine gray metal grain, many very fine directionally consistent marks, short silver abrasion gouges, clusters of handling wear and subtle brown oxidation around scratches. Top-right: worn, subdued green-grey painted metal. Mostly intact matte olive-drab coating with small irregular metallic chips that reveal faint cold gray substrate, powdery ochre dirt in scuffs, moderate wear coverage 15 to 25 percent, no panel edges. Bottom-left: dark gray textured engineering polymer with dense tactile stipple, short rub marks, patchy desaturated hand grime, tiny dust trapped in the texture, no repeating stamped shape. Bottom-right: ageing light-to-medium olive-gray concrete armory wall with visible pores, sooty muted damp streaks and patches of embedded sand, very restrained rusty bleed, no wall geometry or seams. Worn, analog, hand-used realism, neutral dark values, physically plausible colors for repeatable PBR textures. Fine and medium scale texture with no camera perspective. No lighting falloff, objects, borders, weapons, assembled props, lettering, layout marks, cast shadows, logo, tiles within a quadrant, or background.

## Фотограмметрия

Модель [Rock Face 02](https://polyhaven.com/a/rock_face_02) от Dario Barresi и Rico Cilliers взята из Poly Haven под [CC0](https://polyhaven.com/license). В `assets/art/models/rock_face_02.glb` упакованы исходный меш и карты цвета, нормалей, шероховатости и AO в разрешении 1K. Godot импортирует текстуры в Basis Universal и генерирует LOD.

### Участок перед главными воротами

В `assets/art/materials/approach` лежат карты цвета, нормалей и объединённые карты затенения и шероховатости в 2K. Шейдер смешивает материалы по всему участку от утоптанного песка в проезде до осыпи и открытого камня у скал.

- [Gravelly Sand](https://polyhaven.com/a/gravelly_sand), Dario Barresi, CC0.
- [Dry Riverbed Rock](https://polyhaven.com/a/dry_riverbed_rock), Amal Kumar, CC0.
- [Boulder 01](https://polyhaven.com/a/boulder_01), Rico Cilliers, CC0. Меш и карты 2K собраны в один GLB. Godot генерирует LOD при импорте и строит коллизии по видимой форме.
- [Namaqualand Cliff 02](https://polyhaven.com/a/namaqualand_cliff_02), Dario Barresi и Rico Cilliers, CC0. Карты 1K упакованы в GLB. Скан упрощён с 194 080 до 24 259 треугольников, при импорте Godot готовит дальние LOD. Две крайние гряды используют этот меш для визуала и коллизии.

### Дальние гряды

Дальний силуэт запечён из открытых карт высот [USGS 3DEP](https://www.usgs.gov/3d-elevation-program/about-3dep-products-services). Три участка переразмечены по азимуту вокруг каньона и объединены в один меш с 41 472 треугольниками. Дальняя дымка реагирует на время суток и бурю.

Для повторного запекания выгрузите через [3DEPElevation Export Image](https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer/exportImage) три растра 193×145 в формате TIFF F32 без сжатия, с системой координат EPSG:4326 и без подгонки пропорций. Затем выполните `python3 art_source/build_horizon.py <папка_с_растрами>`.

- `chisos.tif` с границами `-103.410,29.191,-103.239,29.336`
- `organ.tif` с границами `-106.648,32.284,-106.452,32.469`
- `henry.tif` с границами `-110.942,37.848,-110.632,38.177`

### Материалы периметра

Материалы стен, ворот и огневых площадок используют карты цвета, нормалей и упакованные карты затенения и шероховатости в 2K из `assets/art/materials/fortification`. У стали приглушена насыщенность и увеличена шероховатость для матовой окраски.

- [Concrete Wall 007](https://polyhaven.com/a/concrete_wall_007), Charlotte Baglioni, Dario Barresi и Rico Cilliers, CC0.
- [Blue Metal Plate](https://polyhaven.com/a/blue_metal_plate), Rob Tuytel, CC0.

## Орбитальная доставка

`build_cruiser.py` собирает оригинальную модель крейсера с ангаром для доставки. Выполните `python3 art_source/build_cruiser.py`, чтобы пересобрать `aster_orbital_cruiser.glb`.
