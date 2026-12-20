#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$project"
godot="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
if [[ ! -x "$godot" && -x "$project/.tools/Godot.app/Contents/MacOS/Godot" ]]; then
    godot="$project/.tools/Godot.app/Contents/MacOS/Godot"
fi

target="$project/dist/Outpost Aster.app"
mkdir -p "$project/dist" "$project/.tools/tmp"
staging="$(mktemp -d "$project/.tools/tmp/macos-export.XXXXXX")"
candidate="$staging/Outpost Aster.app"
previous="$staging/Previous.app"

cleanup() {
    if [[ -e "$previous" && ! -e "$target" ]]; then
        mv "$previous" "$target" || return
    fi
    rm -rf "$staging"
}
trap cleanup EXIT

"$godot" --headless --path "$project" --editor --import
"$godot" --headless --path "$project" --export-release macOS "$candidate"
cp "$project/assets/audio/turrets/CREDITS.txt" "$candidate/Contents/Resources/Aster-Turret-Audio-CREDITS.txt"
cp "$project/assets/audio/movement/CREDITS.txt" "$candidate/Contents/Resources/Aster-Movement-CREDITS.txt"
cp "$project/assets/audio/audio-03/CREDITS.txt" "$candidate/Contents/Resources/Aster-Audio-03-CREDITS.txt"
cp "$project/assets/audio/audio-05/CREDITS.txt" "$candidate/Contents/Resources/Aster-Audio-05-CREDITS.txt"
codesign --force --sign - "$candidate"
codesign --verify --deep --strict "$candidate"

if [[ -e "$target" ]]; then
    mv "$target" "$previous"
fi
mv "$candidate" "$target"
printf 'macOS build: %s\n' "$target"
