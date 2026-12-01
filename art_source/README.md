# Графика «Форпоста Астер»

## Blender-пакет приоритета 1

Редактируемый исходник `priority_1/priority_1.blend` содержит 83 игровых меша в коллекциях Turrets, Beetles, Carbine и Fortifications и упакованные карты контактного AO. Прежние GLB остались исходными сетками. Для первого прохода Blender запёк AO по второму UV-каналу. Повторяемые карты цвета, normal и roughness остаются на первом UV. Состав и единицы модели проверены перед заменой. Дневная и ночная проверка в Godot описана в [графической спецификации](../docs/GRAPHICS.md).

Экспортировать из сохранённого Blender-исходника можно в отдельный каталог для проверки.

```sh
blender -b --python-exit-code 1 --python art_source/priority_1/bake_contact.py -- \
  --blend art_source/priority_1/priority_1.blend --export-dir .tools/priority_1-export
```

Импорт `--legacy-dir assets/art/models` повторяет миграцию старого GLB и первичное запекание. Для обычных художественных правок открыть уже сохранённый `.blend` и экспортировать из него. В игровом каталоге `assets/art/models/priority_1/` AO встроен в GLB. Для этих файлов Godot должен сохранять встроенное изображение и генерировать LOD. Отдельная эталонная сборка «Жала» сохранена в каталоге `stinger/`.

## Пять корабельных семейств турелей

Игровые ресурсы загружаются из `assets/art/models/turrets/fleet/`. Исходники Blender в `art_source/turrets/fleet/` содержат редактируемые high-poly детали и шесть групп собранных игровых моделей с запечёнными материалами. Коллекции `Rank 0`–`Rank 5` в группе `Assembled baked variants` позволяют переключить комплектацию в Outliner. Исходные принятые модели Т‑1 лежат в `art_source/turrets/t1_accepted/`. Исходники и ассеты предыдущего прохода сохраняются для архива, строительных и повреждённых элементов и особых боеприпасов.

`fleet_geometry.py` строит семейства Т‑2–Т‑5 по собственным профилям. `fleet_coatings.py` задаёт материалы брони, открытой стали, уплотнений, оптики и сигнальной керамики. `fleet_export.py` готовит UV отдельных компонентов, запекает Base Color, normal, emission и ORM и экспортирует геометрию в её локальных координатах. По умолчанию атлас семейства имеет размер 2048². В Blender варианты можно собирать в стойку, поворотный блок, узел тангажа и каретку отдачи. В Godot те же компоненты монтируются на штатные узлы. Импорт генерирует LOD и теневые меши, встроенные карты используют Basis Universal.

```sh
blender -b -t 4 --python-exit-code 1 --python art_source/turrets/fleet_export.py -- \
  thresher --out .tools/turret-fleet/thresher
"$GODOT" --path . --script res://art_source/bake_terminal_models.gd -- --automated --turret-icons
```

Имена для экспорта в порядке Т‑1–Т‑5: `thresher`, `stinger`, `dragonfly`, `bulba`, `dreadnought`.

## Противники

Девять редактируемых `.blend` лежат в `fauna/models/`. Коллекция **Assembled specimen** показывает игровые меши с PBR-картами. **Assembled high-poly** показывает исходные анатомические секции с материалами Blender. Группы **High-poly anatomy** и **Game export cages** содержат раздельные модули. Позиции узлов сборки совпадают с локальными креплениями в Godot, включая оси крыльев, хвост и чашу катапульты. Игровые ресурсы загружаются из `assets/art/models/fauna/`.

Очерки и сечения панциря, тела и органов заданы в `fauna/design.py`. `anatomy.py` соединяет их в непрерывные поверхности с опорными гребнями, суставами и перекрывающимися пластинами. `materials.py` хранит палитры и карты вен перепонки. `baking.py` разворачивает игровые секции, запекает базовый цвет, нормали и ORM и экспортирует GLB. Для хитина металлический канал нулевой, глаза используют отражение. В Blender камеры позволяют сравнить три ракурса; режим `--clay` показывает нейтральную геометрию.

```sh
blender -b -t 4 --python-exit-code 1 --python art_source/fauna/build.py -- \
  ground --out .tools/fauna/ground
blender -b -t 4 --python-exit-code 1 --python art_source/fauna/build.py -- \
  ground --out .tools/fauna/clay --clay --views three-quarter profile rear
```

Имена ресурсов `ground`, `flyer`, `catapult`, `kamikaze`, `ram`, `shooter`, `tank`, `transporter`, `super_tank`. Атлас организма по умолчанию 2048². Крылья трёх летающих семейств используют общий материал перепонки с картами 1024×512. В Godot включены импортные LOD, теневой меш и сжатие встроенных карт Basis Universal. Исходные материалы остаются упакованы в `.blend`, старые GLB сохранены отдельно от нового каталога.

```sh
"$GODOT" --headless --path . --script res://tests/fauna_art.gd -- --automated
"$GODOT" --path . --windowed --resolution 1720x720 --script res://tests/fauna_art.gd -- \
  --automated --capture-dir .tools/fauna/night --night
```

Без погодного флага снимается день. `--night` использует штатный фонарик игрока на камере. `--storm` снимает переживших бурю летунов на земле. Для общего боя с 120 жуками `tests/render_probe.gd` принимает `--mixed-beetles --all-turret-upgrades`. При замере используются штатные укрепления, позиции турелей и ландшафт. Смешанный сценарий стартует с полными парками дронов и КСМ.

### Источники прежних ресурсов

Прежние меши жуков и старые генераторы `build_models.py`, `build_special_beetles.py` и `bake_chitin.py` сохранены. Скалолаз использует прежний комплект. Действующий художественный комплект описан ниже.

В игре используются оригинальные модели glTF из `assets/art/models` и материалы из `assets/art/materials`. Геометрия оружия, базы, турелей и жуков собрана специально для проекта. Импортированные меши используются как визуальные узлы над существующей физикой, а модель каждой турели разделена на основание, поворотный блок и наклоняемое оружие. В Godot включены упрощённые уровни детализации мешей. Для фактур используются карты нормалей, мип-уровни и VRAM-сжатие.

Карабин собран из корпуса со сквозным прикладом и открытым прицелом, съёмного магазина и двух отдельных рук. Верхняя и нижняя части цевья разнесены и оставляют видимым кожух ствола. Для корпуса используются карты сатинированной стали и полимера, для меток и прицела применяется холодное свечение. У жука отдельные меши для опорных лап, хватательных конечностей и двух частей хвоста.

`python3 art_source/build_models.py` повторно собирает базовые модели. Команда `python3 art_source/build_fortifications.py` запекает фасад, консольный выступ для Т-2, госпиталь, детали Т-5 «Дредноут», открытые ящики, слои патронов, повреждения Т-1 и гнёзда. Команда `python3 art_source/build_turret_family.py` воспроизводит прежние сетки Т‑1–Т‑4 для архивного пакета. Скрипт `art_source/bake_textures.gd` запекает атласы материалов и дневную панораму. Для запекания текстур каньона передайте исходный атлас:

```sh
"/Applications/Godot.app/Contents/MacOS/Godot" --headless --path . \
  --script res://art_source/bake_textures.gd -- --canyon-atlas /путь/к/атласу.png
```

### Т‑2 «Жало» при полном тюнинге

Эталон собран в Blender 5.3. Файл `stinger/stinger_max.blend` содержит редактируемую коллекцию high-poly, игровую сборку с точками наведения и упакованный атлас 4K. Чтобы воспроизвести GLB и студийные ракурсы, выполните `blender --background --python art_source/stinger/bake.py -- --output .tools/stinger/export` из корня проекта. Godot использует `assets/art/models/stinger_max.glb` при завершении всех веток тюнинга Т‑2.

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

## Шаги игрока

Шаги по стали и песку взяты из полевых записей под CC0. Записи разделены на отдельные шаги, сведены в моно и выровнены по громкости.

- [Steps boots on metal surface, RFCaldas](https://freesound.org/people/RFCaldas/sounds/749711/)
- [Footsteps wearing sneakers walking on sand gravel pathway in the desert, Félix Blume](https://freesound.org/people/felix.blume/sounds/705745/)

## Перезарядка автомата

Щелчок фиксатора, снятие и посадка магазина и движение затвора собраны из коротких фрагментов записей металлических механизмов под CC0. Фрагменты сведены в моно, подрезаны и смешаны с изменением высоты тона.

- [Closing the metal drawer 006, AudioPapkin](https://freesound.org/people/AudioPapkin/sounds/816652/)
- [Metal Latching_1-2.aif, lucaslara](https://freesound.org/people/lucaslara/sounds/154447/)
- [Metal_Hatch_Small_Fumble_Close_01, Rudmer_Rotteveel](https://freesound.org/people/Rudmer_Rotteveel/sounds/718442/)

## Орбитальная доставка

`build_cruiser.py` собирает оригинальную модель крейсера с ангаром для доставки. Выполните `python3 art_source/build_cruiser.py`, чтобы пересобрать `aster_orbital_cruiser.glb`.
