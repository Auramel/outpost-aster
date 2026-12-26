# Чёрный арсенал оператора

26 декабря 2026 года · интеграция от `59ac845` · [манифест поставки](manifest.json) от `3416ffb`.

Автор проекта передал комплект Outpost-Aster-HQ-Arsenal и согласовал чёрное покрытие для пяти моделей. [Общий лист](previews/line.png), [профиль А-02](previews/hero_rifle.png) и [ракурс стрелка](previews/operator_rifle.png) — рендеры для сравнения. Проверки в [checks](checks/) относятся к исходному комплекту в Blender 4.3.2 и Godot 4.8. Игровую версию проверяют отдельно.

| Образец | Игровой GLB | Исходник | Оси и привязки | Треугольники модели | Треугольники нагрева |
|---|---|---|---|---:|---:|
| А-02 | [carbine](../../assets/art/models/aster-02/carbine.glb) | [rifle](blender/rifle.blend) | [JSON](checks/rifle.json) | 113 840 | 4 034 |
| М-75 | [lmg](../../assets/art/models/arsenal/lmg.glb) | [lmg](blender/lmg.blend) | [JSON](checks/lmg.json) | 145 100 | 1 334 |
| ДК-12 | [shotgun](../../assets/art/models/arsenal/shotgun.glb) | [shotgun](blender/shotgun.blend) | [JSON](checks/shotgun.json) | 77 704 | 2 770 |
| СВ-12 | [sniper](../../assets/art/models/arsenal/sniper.glb) | [sniper](blender/sniper.blend) | [JSON](checks/sniper.json) | 82 188 | 3 396 |
| РГ-4 | [launcher](../../assets/art/models/arsenal/launcher.glb) | [launcher](blender/launcher.blend) | [JSON](checks/launcher.json) | 65 576 | 1 498 |

В Blender сцена Source хранит раздельные элементы. В сцене GLB находятся объединённые подвижные детали с готовой окраской. Сцены редактируются независимо. [Генератор](source/build.py) создаёт геометрию, [покрытия](source/finish.py) задают палитру и три карты 1536 × 1536. [Экспорт](source/pack.py) сохраняет UV, касательные, нормали и цвета вершин с затенением и износом. Оси GLB — вперёд −X и вверх +Y. У М-75 Belt находится внутри Magazine.

## Проверка и пересборка

[SHA256SUMS](SHA256SUMS) описывает полную авторскую поставку, включая отдельный проект осмотра и служебные документы. В репозитории модели лежат по путям current_project_path из манифеста. Из корня игры для проверки ресурсов без Blender и Godot выполните

```sh
python3 art_source/arsenal-black/heat.py
(cd art_source/arsenal-black && grep -E '  (blender/|source/|previews/|checks/|manifest.json)' SHA256SUMS | shasum -a 256 -c -)
```

[heat.py](heat.py) сверяет контрольные суммы GLB и трёх встроенных карт, состав узлов, иерархию ленты, координаты, атрибуты и число треугольников. Затем он заново вычисляет маски и сравнивает их с игровыми файлами. Используйте Python 3.9 или новее с включёнными проверками assert. Для записи масок добавьте `--write`. При замене исходных моделей сначала сверьте вырезы, границы металла и новые контрольные суммы.

Участки атласа повторяются. Генератор выбирает треугольники Body по UV материала и расстоянию до оси Muzzle. У РГ-4 металл начинается примерно в 9 мм за Muzzle. Резиновая кромка и подвижная крышка исключены. Поверхность нагрева смещается на 55 мкм по нормали. Прозрачность уменьшается вдоль ствола. [FX‑01](../../assets/fx01/kit/heat.gd) управляет цветом, [FX‑04](../../assets/fx04/kit/salvo.gd) хранит одно состояние для каждого образца из четырёх. У А-02 своё состояние в FX‑01. Общее покрытие при нагреве не меняется.

Для авторской пересборки укажите исполняемый файл Blender через BLENDER, пути к DejaVu Sans Bold и DejaVu Sans Mono через OA_FONT и OA_MONO. Из корня проекта выполните

```sh
src=art_source/arsenal-black/source
out=.tools/tmp/arsenal-black/art/rebuild
for model in rifle lmg shotgun sniper launcher
do
  "$BLENDER" -b --factory-startup --python-exit-code 1 --python "$src/run.py" -- "$model" "$out"
done
"$BLENDER" -b --factory-startup --python-exit-code 1 --python "$src/test_view.py" -- "$out"
"$BLENDER" -b --factory-startup --python-exit-code 1 --python "$src/studio.py" -- line "$out" 1800 74
```

Кэш покрытий создаётся в соседнем с rebuild каталоге tmp. Изменения генератора материала проверяйте с чистым кэшем. Результат пересборки зависит от версии Blender и шрифта. Штатные GLB скопированы без повторного экспорта.

## Происхождение и права

Игровые ресурсы, исходники Blender, Python и изображения получены от автора для «Форпоста Астер». Отдельный лицензионный файл к этой поставке не приложен. Условия распространения за пределами проекта не указаны. В генераторах надписей и рендеров указаны локальные шрифты DejaVu. Файлы шрифтов в комплект не входят. Для запуска игры они не требуются. Происхождение действующих эффектов приведено в описаниях [FX‑01](../fx01/SOURCES.md) и [FX‑04](../fx04/SOURCES.md).
