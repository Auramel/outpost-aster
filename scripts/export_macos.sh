#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$project"
if [[ "${1:-}" != --oa-managed ]]; then
    exec "${PYTHON:-python3}" -B "$project/scripts/oa_workspace.py" run --task macos-export --exclusive --expect-gb 2.5 -- bash "$project/scripts/export_macos.sh" --oa-managed
fi
: "${OA_TASK_DIR:?managed workspace required}"
godot="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
if [[ ! -x "$godot" && -x "$project/.tools/Godot.app/Contents/MacOS/Godot" ]]; then
    godot="$project/.tools/Godot.app/Contents/MacOS/Godot"
fi

if [[ -L "$project/dist" || -L "$project/dist/Outpost Aster.app" ]]; then
    echo "Refusing a redirected export destination" >&2
    exit 1
fi
bash "$project/native/build_macos.sh"
target="$project/dist/Outpost Aster.app"
mkdir -p "$project/dist" "$project/.tools/tmp"
staging="$(mktemp -d "$OA_TASK_DIR/macos-export.XXXXXX")"
candidate="$staging/Outpost Aster.app"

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

"${PYTHON:-python3}" -B - "$candidate" "$target" <<'PY'
import ctypes, os, plistlib, sys
from pathlib import Path
candidate, target = map(Path, sys.argv[1:])
root = Path.cwd()
scratch = Path(os.environ["OA_TASK_DIR"])
if (target != root / "dist/Outpost Aster.app" or scratch.parent != root / ".tools/tmp/macos-export"
        or candidate.parent.parent != scratch or candidate.name != target.name):
    raise SystemExit("Unexpected export path")
for path in (candidate, target):
    if path.resolve() != path:
        raise SystemExit("Redirected export path")
    if path == target and not path.exists():
        continue
    info = path / "Contents/Info.plist"
    if info.resolve() != info:
        raise SystemExit("Unexpected bundle metadata")
    bundle = plistlib.loads(info.read_bytes())
    if (bundle.get("CFBundleIdentifier"), bundle.get("CFBundleExecutable")) != ("local.outpost.aster", "Форпост Астер"):
        raise SystemExit("Unexpected bundle identity")
if not os.path.lexists(target):
    os.rename(candidate, target)
else:
    libc = ctypes.CDLL(None, use_errno=True)
    # Darwin RENAME_SWAP exchanges directories atomically on the same volume.
    if libc.renamex_np(os.fsencode(candidate), os.fsencode(target), 2) != 0:
        code = ctypes.get_errno()
        raise OSError(code, os.strerror(code), target)
PY
printf 'macOS build: %s\n' "$target"
