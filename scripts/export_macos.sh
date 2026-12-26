#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$project"
godot="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
if [[ ! -x "$godot" && -x "$project/.tools/Godot.app/Contents/MacOS/Godot" ]]; then
    godot="$project/.tools/Godot.app/Contents/MacOS/Godot"
fi

bash "$project/native/build_macos.sh"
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
cp "$project/native/GODOT_CPP_LICENSE.md" "$candidate/Contents/Resources/GODOT_CPP_LICENSE.md"
library="$candidate/Contents/Frameworks/libaster.template_release.dylib"
for arch in arm64 x86_64; do lipo -archs "$library" | grep -qw "$arch"; done
codesign --verify --strict "$library"
codesign --force --sign - "$candidate"
codesign --verify --deep --strict "$candidate"

if [[ -e "$target" ]]; then
    mv "$target" "$previous"
fi
mv "$candidate" "$target"
printf 'macOS build: %s\n' "$target"
