# КЗ-05 «Бархан» Light

30 декабря 2026 года · от `e822c2c`. Игровая модель получена из предоставленного KZ05-Barkhan-Light.glb. Здесь лежат инструменты из KZ05-Barkhan-Source.zip. Сборка требует macOS, Python 3, clang++ и исходную модель до переноса. Из корня проекта выполните

```sh
mkdir -p .tools/tmp/light
cp art_source/canyon23/operator/light/* .tools/tmp/light/
git show e822c2c:assets/art/models/canyon23/operator/operator.glb > .tools/tmp/light/base.glb
ASTER_BASE="$PWD/.tools/tmp/light/base.glb" bash .tools/tmp/light/build.sh
python3 -B art_source/canyon23/operator/check_barkhan.py .tools/tmp/light/Barkhan.glb
```

Сборка создаёт .tools/tmp/light/Barkhan.glb. Пустынную окраску в игре задаёт [материал](../../../../scripts/desert.gdshader).
