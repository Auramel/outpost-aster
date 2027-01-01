# Карта систем

## Живой гарнизон · 2027-01-01 · от `ad2d801` с локальным этапом 8

[Директор](../../scripts/garrison_director.gd) · [назначения и рейсы](../../native/src/garrison.h) · [проходы](../../scripts/garrison_routes.gd) · [цели](../../native/src/garrison_combat.h) · [оружие](../../scripts/garrison_combat.gd) · [КП-12](../../scripts/manual_hmg.gd) · [склад](../../scripts/supply.gd) · [корабль](../../scripts/garrison_transport.gd) · [позы](../../scripts/garrison_view.gd) · [проверки](../garrison/acceptance.md).

## Рой и окружение · этап 8 · 1 января 2027 года · от `ad2d801`

[Реальные выходы на земле](../../native/src/swarm_valley.h) · [вылет из шахт](../../scripts/horde_air.gd) · [изолированный старт](../../scripts/swarm_frontage.gd) · [контроль фронта](../../tests/stage8_frontage.gd) · [опора на рельеф](../../native/src/ground_survey.h) · [ошибка сеток](../../art_source/fauna/r2/lod_table.py) · [серии Release](../../tests/stage8_matrix.py) · [отчёт](../OPTIMIZATION_STAGE8.md).

## ПВО Т-4 · 30 декабря 2026 года · от `f863573`

[Покупка](../../scripts/tuning_panel.gd) · [Ранги и цена](../../scripts/turret_tuning.gd) · [Два запаса](../../scripts/turret.gd) · [Порядок целей](../../native/src/swarm_combat.h) · [Распределение ракет](../../scripts/bulba_air.gd) · [Самонаведение](../../scripts/ballistics.gd) · [Приказ с карты](../../scripts/field_support.gd) · [Оценка угрозы](../../scripts/threat.gd).

[Проверка боя и снабжения](../../tests/bulba_air.gd) использует --headless --fixed-fps 60 --script tests/bulba_air.gd -- --automated. Стенд сам создаёт нативный пул и в конце проверяет контрольный режим. [Пусковые шахты](../../tests/turret_art.gd) · [F6](../../tests/full_base.gd) · [Боевой терминал](../../tests/bulk_upgrades.gd) · [Энциклопедия](../../tests/encyclopedia.gd).

## Начало партии · 30 декабря 2026 года · от `f863573`

[Начальный состав и интервалы](../../scripts/balance.gd) · [Установка и БК](../../scripts/outpost.gd) · [Терминал базы](../../scripts/tuning_panel.gd) · [Обычные подкрепления](../../scripts/assault.gd) · [Редкий штурм](../../scripts/horde.gd).

[Позиции и ремонт](../../tests/red_canyon_defenses.gd) · [F6](../../tests/full_base.gd) · [Поток в нативном матче](../../tests/assault_stream.gd) · [Занятые пещеры, погода и лимиты в HQ-14](../../tests/siege_groups.gd) · [Замеры](../PERFORMANCE.md#поток-от-улья).

## Рой 4–6 · 30 декабря 2026 года · от 344a711

2 января 2027 года · от `8993c4d`. В [перечне видов](../../scripts/bug.gd) 12 записей с номерами от 0 до 11. Громокрыл сохраняет номер 11 и исходный порядок сброса яиц. [Регистрация](../../native/src/swarm_species.h) и [подкрепления](../../native/src/swarm_reserve.h) используют тот же диапазон. Локальной пылевой завесы больше нет. Погода по-прежнему управляет вылетом и гибелью летунов.

[Начало матча](../../scripts/game.gd) · [выпуск и учёт](../../scripts/swarm_match.gd) · [общий шаг и события](../../scripts/swarm_runtime.gd) · [план волны](../../scripts/horde.gd) · [наземные выходы](../../scripts/horde_ground.gd) · [эшелоны полёта](../../scripts/horde_air.gd) · [профили и загрузка](../../scripts/swarm_air.gd).

[Полёт](../../native/src/swarm_flight.h) · [Хватун](../../native/src/swarm_flight_cargo.h) · [Шершень](../../native/src/swarm_flight_needle.h) · [Смертник](../../native/src/swarm_flight_kamikaze.h) · [Громокрыл](../../native/src/swarm_flight_eggs.h) · [контакты](../../native/src/swarm_contacts.h) · [плотность наземных](../../native/src/swarm_density.h) · [матрицы модели](../../native/src/swarm_view.h).

[Выбор численности](../../tests/swarm_size.gd) · [сохранность и перезапуск](../../tests/swarm_match.gd) · [потери и десант](../../tests/swarm_air_losses.gd) · [оборона](../../tests/swarm_defense.gd) · [узкие проходы](../../tests/swarm_maps.gd) · [длинные бои](../../tests/swarm_regression.py) · [Release и трассы](../../tests/swarm_air.py) · [полный матч Release](../../tests/swarm_match.py).

[Подготовка долины](../../art_source/maps/red-canyon/authored_valley.py) · [направляющие](../../art_source/maps/red-canyon/author_navigation.py) · [развёртывание фронта](../../native/src/swarm_valley.h) · [проверка опоры и выходов](../../tests/swarm_valley.gd) · [покрытие в бою](../../tests/swarm_front.py).

## Рой 3 · 30 декабря 2026 года · от 6187513

[Профили и события](../../scripts/swarm_ground.gd) · [пул видов](../../native/src/swarm_species.h) · [состояния и способности](../../native/src/swarm_roles.h) · [окружение](../../scripts/swarm_roles.gd) · [нагрузка](../../tests/swarm_ground.py) · [парное сравнение с HQ-14](../../tests/swarm_compare.py) · [маршрут у скал](../../tests/swarm_stalls.gd) · [художественная проверка](../GRAPHICS.md). Входы 18–25 в [Проверке роя](../../scripts/Проверка%20роя.command). Обычная игра остаётся на HQ-14.

## Рой 2.3 · 29 декабря 2026 года · от 6840f2f

[Запуск](../../scripts/Проверка%20роя.command) · [бой и счётчики](../../scripts/swarm_battle.gd) · [ядро](../../native/src/swarm_march.h) · [маршруты](../../native/src/swarm_routes.h) · [опора на скалах](../../native/src/swarm_recovery.h) · [попадания](../../native/src/swarm_combat.h) · [раны](../../native/src/swarm_damage.h) · [разведка](../../native/src/swarm_contacts.h) · [отрисовка](../../scripts/swarm_march_view.gd) · [LOD и матрицы MultiMesh](../../native/src/swarm_view.h) · [тени и геометрия](../../tests/swarm_damage.gd) · [обход скалы](../../tests/swarm_routes.gd) · [контроль потерь](../../tests/swarm_casualties.gd) · [измерения](../PERFORMANCE.md). Граница сцены и ядра описана в [архитектуре](ARCHITECTURE.md).

## HQ-9

[Нативное движение](../../native/src/ground_spacing.cpp) · [вызов пакета](../../scripts/assault.gd) · [обновление поз](../../scripts/bug.gd) · [чтение в разведке](../../scripts/recon_contacts.gd). Границы и инварианты в [архитектуре](ARCHITECTURE.md), тесты и отклонённые эксперименты в [HQ-9](../HQ9.md).

## HQ-8 · нативные расчёты

| Владелец C++ | Граница в GDScript | Проверка |
|---|---|---|
| [ground_spacing](../../native/src/ground_spacing.cpp) · соседство, расхождение, торможение | assault и bug передают состав, координаты и направление. Столкновения остаются у Jolt | dense_spacing, native_spacing, dense_march |
| [target_order](../../native/src/target_order.cpp) · отбор и ранжирование прямых целей | turret задаёт веса и проверяет линию огня. Баллистика и навесная артиллерия отдельно | native_targets, march_cost --horde --targets |

[Сборка](../../native/README.md) · [Контракт](ARCHITECTURE.md) · [Проверка боя](../HQ8.md).

21 декабря 2026 года · от e44f33d

Точки входа в [scripts](../../scripts) указаны без расширения .gd. Сценарии проверок находятся в [tests](../../tests).

| Область | Основные файлы | Спецификация |
| --- | --- | --- |
| Матч, экономика, развитие | game, balance, economy_tuning, tuning | [Прогрессия](../PROGRESSION.md) |
| Осада, жуки, повреждения | assault, horde, bug, flying_bug, damage | [Осада](../SIEGE_02.md) |
| Боец и оружие | player, operator_weapons, operator_bipod, weapon_view, ballistics | [Оператор](../OPERATOR.md) |
| Оборона и ремонт | turret, turret_tuning, structure, engineering, engineer | [Прогрессия](../PROGRESSION.md) |
| Снабжение и разведка | supply, ammo_fleet, recon, recon_flight, tactical_map | [Разведка](../RECON_FLEET.md) |
| Карта и разметка | red_canyon, outpost, map_review, map_notes | [Каньон](../CANYON_23.md) |
| Меню, HUD и энциклопедия | ui, hud, codex, codex_catalog, codex_viewer | [Интерфейс](../UI.md) |
| Свет, окружение, эффекты | daylight, terrain, effects, graphics_settings | [Графика](../GRAPHICS.md) |
| Звуковые события | acoustics, weapon_audio, turret_audio, environment_audio | [Звук](../AUDIO.md) |
