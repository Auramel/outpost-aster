# Environment Revision 01

Редактируемые источники для визуального комплекта окружения. Единица сцены равна метру. Blender экспортирует glTF с осью Y вверх. Размещение и трансформации задаются штатными фабриками Godot.

- **Укрепления.** [fortifications.blend](fortifications.blend) хранит геометрию обеих линий стены, проездов, постаментов, щитов, настила и проломов. Экспорт [build_fortifications.py](build_fortifications.py) пишет один индексированный меш на GLB в [fortification](../../assets/art/models/environment_01/fortification). Отделка задаётся во время подключения общими картами.
- **Природа.** [canyon_geology.blend](canyon_geology.blend), [canyon_topography.blend](canyon_topography.blend) и [nest_colony.blend](nest_colony.blend) содержат локальные скалы и пещеры, дальние высоты и варианты колонии. [build_canyon.py](build_canyon.py) экспортирует библиотеки в [canyon](../../assets/art/models/environment_01/canyon).
- **Инфраструктура.** Исходник командного фасада, двора, склада, госпиталя, технических крыш и закрытых зданий хранится отдельно от укреплений. Сведения о сборке, размерах и картах сведены в [реестр инфраструктуры](../environment_r01/README.md).

Команды рассчитаны на Blender 5.3.0 и запускаются из корня проекта.

~~~sh
BLENDER="/Applications/Blender.app/Contents/MacOS/Blender"
"$BLENDER" --background --factory-startup --threads 4 --python art_source/environment_01/build_fortifications.py
"$BLENDER" --background --factory-startup --threads 4 --python art_source/environment_01/build_canyon.py
"$BLENDER" --background --factory-startup --threads 4 --python art_source/environment_r01/build_infrastructure.py
~~~

Папки с редактируемыми источниками исключены из импорта Godot через .gdignore. В игровые каталоги попадают GLB и настройки импорта. Для архитектурных модулей включено создание LOD. Повторяемые поверхности используют общие ресурсы PBR. Blender-сцена сохраняет связанные карты и материалы для последующего редактирования.

## Материалы и права

- Комплект переиспользует Concrete Wall 007, Charlotte Baglioni, Dario Barresi и Rico Cilliers, CC0. В Godot назначаются цвет, нормали и каналы AO / roughness / metallic из упакованной карты. [Poly Haven](https://polyhaven.com/a/concrete_wall_007)
- Для окрашенных поверхностей применяется Blue Metal Plate, Rob Tuytel, CC0. Палитра задаётся отдельно для бетона, листовой стали, технической маркировки и защитных кожухов. [Poly Haven](https://polyhaven.com/a/blue_metal_plate)
- Природный комплект использует текстуры и фотограмметрию, которые уже входят в Aster. Исходные авторы и лицензии указаны в [реестре исходников](../README.md). Пики дальнего плана используют прежние высоты USGS 3DEP с более мягкими переходами между образцами. [USGS 3DEP](https://www.usgs.gov/3d-elevation-program/about-3dep-products-services)
