# Карта систем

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
