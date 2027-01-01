set -eu
source "$(dirname "$0")/../../scripts/oa_task.sh"
oa_supervise_task hq12 0.1 "$@"
H="$PWD/.tools/tmp/hq12";G="$PWD/.tools/Godot.app/Contents/MacOS/Godot";export TMPDIR="$OA_TASK_DIR"
mkdir "$H/verbose"
for v in A B B A;do
  i=$(ls "$H/verbose/"|grep -c stdout || :)
  out="$H/verbose/$v-$i"
  /usr/bin/perl -e 'alarm 660;exec @ARGV' "$G" --headless --verbose --path "$H/${v}reg/source" --log-file "$out.log" --fixed-fps 60 --audio-driver Dummy --script res://tests/hq9_lifetime.gd -- --automated --settings-file "$out.cfg" >"$out.stdout" 2>&1
  grep -E '^ASTER LIFETIME|^Leaked instance:|Resource still in use|^HQ9 OBJECTS exit2' "$out.stdout"|head -8|cut -c1-173
done
