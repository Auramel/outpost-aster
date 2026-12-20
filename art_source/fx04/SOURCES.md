# Форпост Астер · FX‑04 · Источники и границы показа

20 декабря 2026 года. Комплект подготовлен для арсенала оператора на [ветке main, коммит 585f9d10](https://github.com/Auramel/outpost-aster/commit/585f9d1075553144719c46d2d0c2c15c2f57c376). Ссылки на игровые файлы закреплены за этой ревизией.

## Модели и материалы

Основой стенда стала песочная серия из игры. В [реестре автомата](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/art_source/README.md#L114-L138) и [описании арсенала](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/art_source/arsenal/README.md#L7-L55) указаны исходники Blender, подвижные детали, система координат и порядок экспорта. Образцы покрытий хранятся в [палитре проекта](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/art_source/arsenal/src/desert.py). Вид от первого лица, геометрию и видимые изменения тюнинга можно сопоставить с [галереей сборки](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/docs/arsenal_1220/index.html) и [графическим стандартом](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/docs/GRAPHICS.md#L140-L164).

В таблице приведены идентификаторы исходных объектов Git. Для сверки модели до импорта выполни `git hash-object` с путём к её GLB. Для файлов распакованного комплекта используй `SHA256SUMS`.

| Предмет или модуль | Исходный GLB | Объект Git |
|---|---|---|
| «Астер‑02» | [carbine.glb](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/assets/art/models/aster-02/carbine.glb) | `b1993172e0da77eb18b813fcaf839be212504e6a` |
| Снайперская винтовка S‑12 AP | [sniper.glb](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/assets/art/models/arsenal/sniper.glb) | `4cb167ef5e2db5e3c967832e43a5062ab158649e` |
| Гранатомёт RG‑4 | [launcher.glb](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/assets/art/models/arsenal/launcher.glb) | `678e3598e6e8caf67f205ac86bf246263870d6a4` |
| Ручной пулемёт М‑75 | [lmg.glb](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/assets/art/models/arsenal/lmg.glb) | `c77756ac029a16a76843880700096a068f11aacd` |
| Помповый дробовик ДК‑12 | [shotgun.glb](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/assets/art/models/arsenal/shotgun.glb) | `06e360ebeee1297a7769ef02726032a234899c7e` |
| Ремонтный инструмент RM‑4 | [field_repair_tool.glb](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/assets/art/models/field_repair_tool.glb) | `d6f17c8384865614275d6145ced8d69d71e903bd` |
| Мачете К‑9 | [knife.glb](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/assets/art/models/arsenal/knife.glb) | `9a74904f28433a110e49f5ac9fecee9ff9d67943` |
| Осколочная граната F‑3 | [frag.glb](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/assets/art/models/arsenal/frag.glb) | `61af20ffaec5064e0de751c26eae6b9b9af45ecd` |
| Импульсная граната P‑8 | [pulse.glb](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/assets/art/models/arsenal/pulse.glb) | `0a77fa33039820c5223c0ca61323ea232d000fe2` |
| Модули «Астер‑02» | [tuning.glb](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/assets/art/models/aster-02/tuning.glb) | `4fe55477884d046e2a23c9a78010fcfdb26db807` |
| Модули четырёх стволов и гранат | [operator_tuning.glb](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/assets/art/models/arsenal/operator_tuning.glb) | `05d9f9948727a4d2f82a0d884b4eb783974b2e96` |
| Силовой модуль RM‑4 | [field_repair_power.glb](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/assets/art/models/field_repair_power.glb) | `0909a73c2f86ce8230de2543fd7edf21a8564f16` |
| Фокусирующие кольца RM‑4 | [field_repair_focus.glb](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/assets/art/models/field_repair_focus.glb) | `235d36a6664a61a4a46769595dea4ebf6187d75f` |
| Раздвоитель RM‑4 | [field_repair_splitter.glb](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/assets/art/models/field_repair_splitter.glb) | `6404a25bbbf4fc25833e739a97e738516a3efd97` |

## Что сверять при подключении

- **«Астер‑02».** [Сборка модели](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/scripts/carbine_model.gd) сдвигает видимый срез вслед за насадками. [Автомат в игре](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/scripts/player.gd#L615-L670) уже использует эффекты FX‑01. Положение вспышки, вылет гильзы и начало расчётной траектории задаются отдельно.
- **S‑12 AP, RG‑4, М‑75 и ДК‑12.** [Скрипт оружия](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/scripts/operator_weapons.gd#L79-L115) задаёт выстрел и количество дробин. У ДК‑12 на один патрон приходятся девять траекторий и один запрос выброса гильзы. В [баллистике](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/scripts/ballistics.gd#L132-L162) для S‑12 AP и RG‑4 выброс гильз отключён. У RG‑4 [координаты канала](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/scripts/weapon_view.gd#L219-L261) зависят от числа ракет в кассете. Для их проверки нужна и частично заряженная кассета.
- **RM‑4.** [Три модуля](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/scripts/repair_tuning.gd) меняют вид инструмента. [Точки работы](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/scripts/player.gd#L672-L695) зависят от фактически выполненного ремонта. Если основная цель уже исправна, в списке могут остаться только соседние объекты.
- **К‑9, F‑3 и P‑8.** Два [движения мачете](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/scripts/weapon_view.gd#L450-L469) и [проверка попадания](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/scripts/operator_weapons.gd#L116-L131) разделены. [Бросок и подрыв гранат](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/scripts/operator_weapons.gd#L132-L203) используют общую траекторию и разные эффекты попадания. Для гранат и четырёх стволов используются [общие привязки модулей](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/scripts/weapon_modules.gd).

## Повторно используемые файлы

[Комплект FX‑01](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/art_source/fx01/Aster-FX-01.zip) содержит генераторы атласа и гильз. У `source/bake.mjs` здесь изменён только путь вывода по умолчанию. Четыре скрипта в `tests/fx01/` — `burst.gd`, `gas.gd`, `heat.gd` и `tracer.gd` — побайтно совпадают с [игровыми файлами FX‑01](https://github.com/Auramel/outpost-aster/tree/585f9d1075553144719c46d2d0c2c15c2f57c376/assets/fx01/kit). Копии нужны для автономных проверок.

| Ресурс FX‑01 | Назначение | Объект Git |
|---|---|---|
| [combustion.png](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/assets/fx01/kit/combustion.png) | Атлас вспышек, газа и следов | `57021baf174f90cae73d6a09a7b1862e84d9fafa` |
| [brass/rifle.glb](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/assets/fx01/kit/brass/rifle.glb) | Гильза «Астер‑02» для ближнего плана | `00a1274c6de14bdf1ee36858ebb1d9c6af497247` |

У гильзы FX‑01 и новой модели пули FX‑04 одинаковое имя файла. В игре [brass.gd](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/assets/fx01/kit/brass.gd) загружает гильзу из `assets/fx01/kit/brass/rifle.glb`. В комплекте FX‑04 `kit/ammo/rifle.glb` содержит модель пули в полёте. При переносе сохрани разные каталоги. Исходники и порядок воспроизведения новых боеприпасов приведены в [описании моделей](kit/ammo/README.md).

Интерактивный просмотр продолжает [стенд FX‑03](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/art_source/fx03/Aster-FX-03.zip). В HTML встроены данные моделей, код WebGL 2, шейдеры и шрифт Exo 2. Авторы шрифта — The Exo 2 Project Authors. Наборы латиницы и кириллицы из `@fontsource-variable/exo-2` распространяются по [лицензии SIL Open Font License 1.1](preview/Exo-2-OFL.txt).

## Что показывает стенд

В [стенде](preview/Aster-FX-04.html) и [ролике](preview/Aster-FX-04.mp4) можно рассмотреть положение вспышек, работу механизмов и реакцию на контакт. Свет и масштаб камеры подобраны для осмотра каждой модели. Материалы упрощены. Мишени и точки контакта условны. Короткие демонстрации, ускоренные повторы и замедленные планы не воспроизводят полный цикл боя.

Темп стрельбы, перезарядку, урон и дальность сверяй с [правилами арсенала](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/docs/PROGRESSION.md#L107-L157) и [ремонта](https://github.com/Auramel/outpost-aster/blob/585f9d1075553144719c46d2d0c2c15c2f57c376/docs/PROGRESSION.md#L176-L185). Закрытие прицела вспышкой, видимость целей в дыму и нагрузку на Mac mini M4 нужно проверять отдельно в матче после интеграции.

Права на модели, знаки и оформление сохраняются за правообладателями проекта. Комплект подготовлен для «Форпоста Астер».
