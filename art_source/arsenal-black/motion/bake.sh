#!/bin/bash
set -euo pipefail

src="$(cd "$(dirname "$0")" && pwd)"
project="$(cd "$src/../../.." && pwd)"
data="$(cd "${1:?Укажите путь до gamedata в STCS WP 3.6}" && pwd)"
godot="${GODOT:-$project/.tools/Godot.app/Contents/MacOS/Godot}"
export W="$project/.tools/tmp/arsenal-motion"
export P="$W/pkm" C="$data/configs/weapons"
mkdir -p "$P" "$W/stcs"
cp "$src/rest.bin" "$W/stcs/"
cp "$data/textures/wpn/wpn_pkm.dds" "$P/texture.dds"
cd "$data/meshes/dynamics/weapons"
python3 -B "$src/omf.py"
python3 -B "$src/convert.py"
cd "$project"
"$godot" --headless --script "$src/bake.gd"
"$godot" --headless --script "$src/feed.gd"
