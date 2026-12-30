#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
: "${PROJECT:=$HOME/Projects/outpost-aster}"
: "${ASTER_BASE:=$PROJECT/assets/art/models/canyon23/operator/operator.glb}"
export ASTER_BASE
test -r "$ASTER_BASE" || { echo "Не найден исходный КЗ-05. Укажите полный путь в ASTER_BASE."; exit 1; }
python3 - <<'PY'
import os,hashlib
from pathlib import Path
src=Path(os.environ['ASTER_BASE'])
if hashlib.sha256(src.read_bytes()).hexdigest()!='108b07b3a5199da85e698fe21721f89e161c68d63edd54605edc439d05bc9a30':
    raise SystemExit('Нужен исходный operator.glb от e822c2c. См. README.md.')
PY
clang++ -O3 -std=c++17 -dynamiclib tangents.cpp -o frames.dylib
clang++ -O3 -std=c++17 -pthread ao.cpp -o ao
clang++ -O3 -std=c++17 tex.cpp -lz -o tex
./tex
python3 build.py --ao
python3 validate.py Barkhan.glb
python3 measure.py Barkhan.glb
