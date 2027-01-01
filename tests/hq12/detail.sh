set -eu
source "$(dirname "$0")/../../scripts/oa_task.sh"
oa_supervise_task hq12 3.8 "$@"
H="$PWD/.tools/tmp/hq12"
case "$1" in A|B) ;; *) exit 2;; esac
export TMPDIR="$OA_TASK_DIR"
export GODOT="$PWD/.tools/Godot.app/Contents/MacOS/Godot"
out="$H/detail$1"
mkdir "$out"
p="$out/source"
cp -cR "$H/$1/source" "$p"
cmp "$p/tests/special_beetles.gd" tests/special_beetles.gd
cmp "$p/tests/flyer_altitude.gd" tests/flyer_altitude.gd
diff -qr "$p/scripts" "$H/$1/source/scripts" > "$out/source.diff"
python3.13 -B - "$p/tests/special_beetles.gd" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1])
s=p.read_text()
for anchor, code in [
 ('_expect(early > 0', 'print("DETAIL early=", early, " late=",late, " first=", kinds, " thresholds=", [game.balance.special_start,game.balance.special_ramp_time,game.balance.tank_start])'),
 ('_expect(dive_bombers >', 'print("DETAIL dive=",dive_bombers," limits=",[game.balance.air_special_chance,game.balance.kamikaze_share,game.balance.air_special_ramp_time])'),
 ('_expect(peeking and retreated', 'print("DETAIL peek=",peeking," retreat=",retreated, " valid=",is_instance_valid(catapult), " last=", [catapult.state, catapult._cover,catapult._firing_position, catapult.global_position] if is_instance_valid(catapult) else [])')]:
 assert s.count(anchor)==1
 s=s.replace(anchor,code+'\n\t'+anchor)
p.write_text(s)
PY
for name in special_beetles flyer_altitude;do
 status=0
 /usr/bin/perl -e 'alarm 480;exec @ARGV' "$GODOT" --headless --path "$p" --log-file "$out/$name.log" --fixed-fps 60 --audio-driver Dummy --script "res://tests/$name.gd" -- --automated --settings-file "$out/$name.cfg" >"$out/$name.stdout" 2>&1 || status=$?
 echo "$name exit=$status"
 grep -E '^DETAIL|^FAIL|T-3 axis|^SCRIPT ERROR:|failures=' "$out/$name.stdout"|head -14
done
