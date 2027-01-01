# КЗ-05 «Бархан» Light

30 декабря 2026 года · от `e822c2c`. Игровая модель получена из предоставленного KZ05-Barkhan-Light.glb. Здесь лежат инструменты из KZ05-Barkhan-Source.zip. Сборка требует macOS, Python 3, clang++ и исходную модель до переноса. Из корня проекта выполните

```sh
python3 -B scripts/oa_workspace.py run --task light --expect-gb 0.6 -- bash -euc '
  cd "$OA_TASK_DIR"
  src="$OLDPWD"
  git -C "$src" show e822c2c:assets/art/models/canyon23/operator/operator.glb > base.glb
  cp "$src"/art_source/canyon23/operator/light/{*.cpp,*.py,build.sh} .
  ASTER_BASE="$PWD/base.glb" bash build.sh
  python3 -B "$src/art_source/canyon23/operator/check_barkhan.py" Barkhan.glb
  mkdir -p "$OA_RESULTS_DIR"
  mv Barkhan.glb "$OA_RESULTS_DIR/"
  echo "$OA_RESULTS_DIR/Barkhan.glb"
'
```

Итоговая модель сохраняется в `.tools/results/light/<идентификатор>/Barkhan.glb`. Пустынную окраску в игре задаёт [материал](../../../../scripts/desert.gdshader).
