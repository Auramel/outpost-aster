#!/bin/bash
set -euo pipefail
for family in "$@"; do
  case "$family" in
    reaper|starbreaker|thunderwing) ;;
    *) echo "Unknown game family: $family" >&2; exit 2 ;;
  esac
done
source "$(dirname "$0")/../../../scripts/oa_task.sh"
oa_supervise_task hq7-anubis-build 1.5 "$@"
cd "$(dirname "$0")"
dest="$PWD/../../../.tools/tmp/hq7-anubis-build"
export TMPDIR="$OA_TASK_DIR" PYTHONDONTWRITEBYTECODE=1
mkdir -p "$TMPDIR" "$dest/logs" "$dest/output"
blender="${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender}"
for family in "$@"; do
  views=(three-quarter profile)
  if [[ "$family" = thunderwing ]]; then views+=(ventral); fi
  "$blender" --background --factory-startup --threads "${THREADS:-4}" --python-exit-code 1 \
    --python source/forge.py -- "$family" --size "${SIZE:-2048}" --out "$dest/output/$family" --views "${views[@]}" >"$dest/logs/$family.log" 2>&1 || { tail -30 "$dest/logs/$family.log"; exit 1; }
  python3 -B source/clip.py "$dest/output/$family"
  python3 -B source/check.py "$dest/output/$family"
done
