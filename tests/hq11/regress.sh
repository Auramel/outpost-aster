#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
h="$PWD/.tools/tmp/hq11"
export TMPDIR="$h/tmp"
g="$PWD/.tools/Godot.app/Contents/MacOS/Godot"
label="$1"
shift
case "$label" in *[!A-Za-z0-9_-]*|'') exit 2;; esac
out="$h/$label"; mkdir "$out"
p="$out/source"
cp -cR "$h/A/source" "$p"
cp tests/hq11/contact.gd.inc "$p/tests/hq11_contact.gd"
if [ "$#" = 0 ];then
 set -- canyon_sand_step hq9_support dense_march native_spacing native_targets hq9_joints \
   hit_contacts hq11_contact hit_silhouette wall_rebuild horde special_beetles anubis_roles \
   flyer_altitude canyon_support storm_combined hq9_lifetime hq10_lifetime smoke
fi
bad=0
for name;do
 case "$name" in *[!A-Za-z0-9_]*|'') exit 2;; esac
 prefix="$out/$name"
 options=(--automated --settings-file "$prefix.cfg")
 if [ "$name" = hit_silhouette ];then options+=(--capture-dir "$out/views");fi
 status=0
 /usr/bin/perl -e 'alarm 660;exec @ARGV' "$g" --headless --path "$p" --log-file "$prefix.log" --fixed-fps 60 \
   --audio-driver Dummy --script "res://tests/$name.gd" -- "${options[@]}" >"$prefix.stdout" 2>&1 || status=$?
 echo "$name exit=$status"
 grep -E '^FAIL|^CONTACT FAIL|SCRIPT ERROR:|failures=|checks=|ASTER CHECKS|^HQ11 VISIT' "$prefix.stdout"|cut -c1-166|head -14
 if [ "$status" != 0 ] || grep -q 'SCRIPT ERROR:' "$prefix.stdout";then bad=1;fi
done
exit "$bad"
