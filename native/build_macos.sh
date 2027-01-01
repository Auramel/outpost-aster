#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
if [[ -f "$root/scripts/oa_workspace.py" && "${1:-}" != --oa-managed ]]; then
    exec "${PYTHON:-python3}" -B "$root/scripts/oa_workspace.py" run --task native --exclusive --expect-gb 0.6 -- bash "$root/native/build_macos.sh" --oa-managed
fi
work="$root/.tools/tmp/hq8"
for path in "$root/.tools" "$root/.tools/tmp" "$work" "$work/src" "$work/tmp" "$work/bin" "$root/native" "$root/native/bin"; do
    if [[ -L "$path" ]]; then
        echo "Refusing a redirected build directory: $path" >&2
        exit 1
    fi
done
mkdir -p "$work/tmp" "$root/native/bin"
export TMPDIR="${OA_TASK_DIR:-$work/tmp}"
cd "$work"
if [[ ! -x venv/bin/scons ]]; then
    "${PYTHON:-python3}" -m venv venv
    venv/bin/python -m pip install --no-cache-dir --disable-pip-version-check scons==4.9.1
fi
if [[ ! -s cpp.tar.gz ]]; then
    curl -fsSL --retry 2 https://codeload.github.com/godotengine/godot-cpp/tar.gz/refs/tags/godot-4.5-stable -o cpp.tar.gz.part
    mv cpp.tar.gz.part cpp.tar.gz
fi
echo "ac78539c0042554c494ea419549d2de88758d448721aeb0e5d41129aa87e339c  cpp.tar.gz" | shasum -a 256 -c -
if [[ ! -f godot-cpp/SConstruct ]]; then
    mkdir -p godot-cpp
    tar -xzf cpp.tar.gz --strip-components=1 -C godot-cpp
fi
cp "$root/native/SConstruct" "$root/native/build_profile.json" .
mkdir -p src
rsync -a "$root/native/src/" src/
for target in template_debug template_release; do
    venv/bin/scons -j4 platform=macos arch=universal target="$target" macos_deployment_target=12.0 build_profile="$work/build_profile.json"
    name="libaster.$target.dylib"
    for arch in arm64 x86_64; do lipo -archs "bin/$name" | grep -qw "$arch"; done
    codesign --force --sign - "bin/$name"
    # Replace the inode as well as the bytes. macOS can retain validated
    # executable pages for an image already loaded by the editor.
    staged="$(mktemp "$TMPDIR/$name.XXXXXX")"
    cp -p "bin/$name" "$staged"
    mv "$staged" "$root/native/bin/$name"
done
