# Клейма и шильдики

20 декабря 2026 года · от `49d6b58` · [Графический стандарт](../../docs/GRAPHICS.md) · [Снимки из игры](../../docs/markings/index.html)

## Исходники и повторная сборка

Источник строк — [ROWS в products.gd](../../scripts/products.gd). Сохраняйте таблицу в синтаксисе JSON, а индексы строками. [Макет](bake.py) отвечает за размеры строк, интервалы, толщину шрифта, отдельную полосу цифр, номера и клейма ОТК личного оружия. Исходный шрифт — [Exo 2](../../assets/ui/Exo2.ttf), The Exo 2 Project Authors, [SIL OFL 1.1](../../assets/ui/Exo2-OFL.txt). Общие для игры файлы хранятся в одном месте.

Из корня, Python 3.13 с Pillow 11.3.0 и NumPy 2.3.3, с тем же FreeType для побитовой проверки. Первая команда обновляет [маску](../../assets/art/markings/imprint.png) и [раскладку](../../scripts/stamp_layout.gd). Вторая сверяет таблицу и распакованные пиксели без записи.

```sh
python3 art_source/markings/bake.py
python3 art_source/markings/bake.py --check
```

Маска 2048×2048 использует R для покрытия, G и B для наклона кромок. Сохраняйте [импорт без потерь с mipmaps](../../assets/art/markings/imprint.png.import) и анизотропную фильтрацию в обоих шейдерах. [Крепления и UV](../../scripts/factory_marks.gd) общие для боевого вида, стойки, просмотра и портретов. [Позиции шильдиков](../../scripts/battery_marks.gd) заданы в локальных координатах узла. Проверяйте фактические точки и слои после монтажа GLB, в том числе на максимуме и при перезарядке. Запуск игры не требует Python, Blender или установленного шрифта.

## Базовые корпуса

Этот шаг нужен при изменениях исходной геометрии или старой литой подписи. [Скрипт](clean_casts.py) открывает восемь [исходных сцен](../arsenal/blender) без перезаписи. [Упаковка](../arsenal/src/packing.py) учитывает старые элементы при размещении атласа и исключает их при записи треугольников. Проверяйте имена отфильтрованных деталей в логе, размеры, оставшиеся треугольники и подвижные группы перед заменой. В этом срезе использован Blender 5.3.1.

```sh
work="$PWD/.tools/tmp/armory-markings"
mkdir -p "$work/casts" "$work/equipment"
blender -b -Y -t 3 --python-exit-code 1 -P art_source/markings/clean_casts.py -- "$work/casts"
# После проверки
for item in frag pulse knife sniper shotgun lmg launcher
do
  cp "$work/casts/$item.glb" assets/art/models/arsenal/
done
cp "$work/casts/repair.glb" assets/art/models/field_repair_tool.glb
```

А-02 собирается [отдельно](../../scripts/carbine_model.gd). КП-12, КЗ-05, турели и мина получают маркировку в Godot. Исходные GLB оператора и стационарного оружия сохраняют прежнюю разбивку. У дронов на геометрии маркировки нет.

## Портреты и проверка

Укажите исполняемый файл Godot 4.7.2. Для отрисовки портретов нужен графический драйвер. Перед последним импортом сверьте семь кадров оснащения. Обновляйте только затронутые модели.

```sh
work="$PWD/.tools/tmp/armory-markings"
mkdir -p "$work/equipment"
export TMPDIR="$work/" ASTER_PROFILE_DIR="$work/profile"
godot --headless --import
godot --script art_source/arsenal/src/rack_portraits.gd
godot --script art_source/build_codex_previews.gd -- repair thresher stinger dragonfly bulba dreadnought
godot --script tests/canyon_thumbnails.gd -- --automated --output-dir "$work/equipment"
# После сверки
for item in operator hmg mine
do
  cp "$work/equipment/$item.png" assets/ui/codex/
done
godot --headless --import
godot --fixed-fps 60 --script tests/mark_gallery.gd -- --automated --capture-dir "$work/cards"
godot --fixed-fps 60 --script tests/mark_gallery.gd -- --automated --capture-dir "$work/ultra" --wide
```

Сверяйте результат с [независимой проверкой карточек](../../tests/encyclopedia.gd), [игровым маршрутом](../../tests/marked_field.gd) и [проверкой 28 номеров](../../tests/marked_battery.gd). Оба разрешения требуют отдельного каталога съёмки. Не подгоняйте размер клейма под миниатюру.
