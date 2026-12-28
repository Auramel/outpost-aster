"""Wadi A/83. From project root run check, install, run, replay and report in sequence."""
import argparse
from collections import Counter
import math
import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys
import types

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
HQ = ROOT / ".tools/tmp/hq12"
BASE = HQ / "wadi"
COPIED = BASE / "siege"
PROJECT = COPIED / "field"
OUT = PROJECT / ".tools/tmp/hq10/siege/w12-heavy-83.json"
sys.path.insert(0, str(ROOT / "tests/hq11"))
import control
import wadi

control.HQ = BASE


def fixture():
    # Keep HQ-10's link guards, manifest, ref command and checks. One extra directory
    # below HQ-12, and a shared measurement lock with the other HQ-12 experiments.
    s = (HQ / "A/source/tests/hq10/siege/siege.py").read_text()
    s = s.replace("ROOT = HQ.parents[2]", "ROOT = HQ.parents[3]")
    s = s.replace('HQ.parent != ROOT / ".tools/tmp"', 'HQ != ROOT / ".tools/tmp/hq12/wadi"')
    s = s.replace('baseline = HQ / edition /', 'baseline = HQ.parent / edition /')
    return s.replace('lock_path = HQ /', 'lock_path = HQ.parent /')


def patch(siege, original):
    splice = siege.splice
    files = siege.observe(original)
    bug, tank, carrier, game, wall, field = siege.FILES
    b = files[bug]
    # The HQ-10 hook already sees before and after each outside translation.
    b = splice(b, "before: Vector3, carried: bool)", "before: Vector3, carried: bool, author: AsterBug)")
    for f, flag in ((tank, "false"), (carrier, "true")):
        call = "_siege_external_step(siege_before, " + flag
        files[f] = splice(files[f], call + ")", call + ", self)")
    for anchor, code in (
        ("\tgeneration += 1", "_h12_serial = 0\n\t_h12_last = []\n\t_h12_ring = []\n\t_h12_head = 0"),
        ("\t_siege_ramp = false", '_h12_phase("pre", at, self, "before")'),
        ("\t_siege_external += 1", '_h12_phase("external", before, author, "carry" if carried else "push")'),
        ("\t_siege_ticks += 1", '''var action := "still"
	if _siege_slide:
		action = "landing" if initial == &"transport_fall" else "slide"
	elif _siege_ramp:
		action = "ramp"
	elif _h12_sand:
		action = "sand"
	elif at != global_position:
		action = str(initial)
	_h12_sand = false
	_h12_phase("post", at, self, action)'''),
        ("\tglobal_position = _sand.point", "if kind == Kind.GROUND:\n\t\t_h12_sand = true"),
    ):
        b = splice(b, anchor + "\n", anchor + "\n\t" + code + "\n")
    files[bug] = b + (HERE / "bug.gd.inc").read_text()
    s = files[field]
    for anchor, add in (
        ("\t_siege_begin()", "\t_h11_begin()"),
        ("\t_siege_finish()", "\t_h11_finish()"),
        ("\t\t_siege_tick()", "\t\t_h11_tick()"),
        ("\t\tstep += 1", "\t\tAsterBug._h12_step = step"),
    ):
        s = splice(s, anchor + "\n", anchor + "\n" + add + "\n")
    anchor = "\tvar record: Dictionary = live[id]\n\tvar row: Dictionary = record.row\n\t_cross(record, bug.global_position)"
    s = splice(s, anchor, "\t_h11_loss(bug)\n" + anchor)
    inc = (HQ / "A/source/tests/hq11/field.gd.inc").read_text()
    inc = splice(inc, "assert(_h11_wadi != null)", '''_h12_trace = FileAccess.open(out + ".trace", FileAccess.WRITE)
		_h12_cases = FileAccess.open(out + ".cases", FileAccess.WRITE)
		assert(_h11_wadi != null and _h12_trace != null and _h12_cases != null)''')
    inc = splice(inc, "_h11_wadi.close()", "_h11_wadi.close()\n\t\t_h12_trace.close()\n\t\t_h12_cases.close()")
    inc = splice(inc, "_h11_query.get_collider_shape_index()]", "_h11_query.get_collider_shape_index(), _h12_hit(_h11_query), from.origin, length]")
    start = inc.index("func _h11_floor(")
    end = inc.index("\t_h11_wadi.store_var([step", start)
    check = inc[inc.index("func _h11_check("):start]
    inc = inc[:start] + '''func _h11_floor(bug: AsterBug, phase: String, slide: bool, y: float, short: Array, upper: Array) -> void:
	var p := bug.global_position
	var gap := Vector2(p.x + 34.45, p.z - 129.01).length()
''' + inc[end:]
    detail = (HERE / "field.gd.inc").read_text()
    files[field] = s + inc + detail
    replay = (HERE / "replay.gd.inc").read_text() + "\n" + detail[detail.index("func _h12_body"):detail.index("func _h12_record")]
    replay += check.replace("bug: AsterBug", "bug: CharacterBody3D").replace("bug._sand", "_terrain")
    return files, replay


def prepare(install):
    src = HQ / "A/source"
    if install:
        if BASE.resolve() != BASE or BASE.exists():
            raise FileExistsError(BASE)
        BASE.mkdir()
        control.copy(HQ / "A/source/tests/hq10/siege", COPIED)
        (COPIED / "siege.py").write_text(fixture())
        control.copy(src, PROJECT)
        siege = control.load_file(COPIED / "siege.py")
    else:
        siege = types.ModuleType("check")
        siege.__file__ = str(COPIED / "siege.py")
        exec(compile(fixture(), siege.__file__, "exec"), siege.__dict__)
        siege.HERE = HQ / "A/source/tests/hq10/siege"
    original = siege.read_files(src)
    files, replay = patch(siege, original)
    if install:
        siege.install("field", "A")
        for path, text in files.items():
            (PROJECT / path).write_text(text)
        with (PROJECT / "tests/wadi_replay.gd").open("x") as f:
            f.write(replay)
        manifest = PROJECT / siege.MANIFEST
        info = json.loads(manifest.read_text())
        info["after"] = siege.digests(files)
        manifest.write_text(json.dumps(info, indent=2))
    print("HQ12 Wadi patches OK", siege.digests(files))


def replay():
    godot = os.getenv("GODOT", str(ROOT / ".tools/Godot.app/Contents/MacOS/Godot"))
    cmd = [godot, "--headless", "--path", str(PROJECT), "--fixed-fps", "60", "--audio-driver", "Dummy",
           "--log-file", str(OUT) + ".static.log", "--script", "res://tests/wadi_replay.gd", "--", str(OUT)]
    log = Path(str(OUT) + ".static.stdout")
    with (HQ / "tmp/measurement.lock").open("a") as lock, log.open("x") as target:
        fcntl.flock(lock, fcntl.LOCK_EX)
        subprocess.run(cmd, check=True, env=dict(os.environ, TMPDIR=str(OUT.parent)), cwd=PROJECT,
                       stdout=target, stderr=subprocess.STDOUT)
    if "SCRIPT ERROR:" in log.read_text() or "HQ12 Wadi static cases" not in log.read_text():
        raise RuntimeError(log)


def measurement(row, hit):
    source = wadi.source(hit)
    if source != "sand":
        return {"source": source, "dy_mm": None, "distance_mm": None}
    return {"source": source, "dy_mm": (hit[0][1] - row[5][1]) * 1000,
            "distance_mm": math.dist(hit[0], row[5]) * 1000}


def report():
    path = Path(str(OUT) + ".wadi")
    result = wadi.analyze(path)
    meta = json.loads(OUT.read_text())
    if meta["steps"] < 9822 or meta["meta"]["mode"] != "storm" or meta["issued"] != [1500, 0]:
        raise ValueError("Incomplete heavy run")
    counts = Counter()
    first = {}
    actors = {}
    others = Counter()
    by_rid = {}
    by_last = Counter()
    examples = {}
    with path.open("rb") as f, Path(str(OUT) + ".trace").open("rb") as g:
        raw = wadi.decode(f)
        next(raw)
        for basic, row in zip(raw, wadi.decode(g), strict=True):
            if basic[:7] != row[:7] or basic[-2:] != row[-2:] or (basic[3] != "post" and basic[7]):
                raise ValueError("Trace mismatch")
            actor = tuple(row[1:3])
            last = row[8]
            if last:
                if last[0] < actors.get(actor, 0) or last[1] > row[0] or last[-1] != row[5]:
                    raise ValueError(f"Unattributed displacement at {row[:4]}")
                actors[actor] = last[0]
            counts[row[3] + "/" + row[9][0]] += 1
            for name, hit in zip(("short", "upper"), row[-2:]):
                source = wadi.source(hit)
                if hit:
                    rid, obj, shape, body = hit[5][:4]
                    if not body or body[:2] != [rid, obj] or body[7] != shape or hit[3:5] != [rid, shape]:
                        raise ValueError(f"Unbound contact {hit}")
                    key = f"{rid}/{obj}/{body[4]}/{shape}/{body[8]}/{body[5]}"
                    by_rid[key] = body[2:4]
                    if source == "other":
                        others[key] += 1
                event = source
                if source == "sand":
                    if measurement(row, hit)["distance_mm"] < 4:
                        continue
                    event = "offset"
                first.setdefault(event, row[:4])
                by_last["/".join((name, event, row[3], last[3] if last else "unknown"))] += 1
                examples.setdefault(event, {"step": row[0], "actor": row[1], "generation": row[2],
                    "phase": row[3], "last": last, "operation": row[9], "capsule": row[10], "hits": row[11:]})
    result.update(by_last=by_last, examples=examples, actions=counts, bindings=by_rid, other_counts=others, first=first, replay=[])
    observed = {}
    with Path(str(OUT) + ".static").open("rb") as static:
        for record in wadi.decode(static):
            for label in record[7]:
                observed[label] = record[:4]
            if any(h[1:3] != record[1:3] or h[0] > record[0] for h in record[8]):
                raise ValueError("Invalid history")
            result["replay"].append({
                "event": record[7], "key": record[:4], "pos": record[5],
                "prior": [r[:6] + [r[8], r[9][0]] for r in record[8]],
                "same_world_exact": record[9] == record[10],
                **{name: [measurement(record, h) for h in pair] for name, pair in (
                    ("original", record[10]), ("repeat", record[9]), ("static", record[-2:]))},
            })
    if observed != first:
        raise ValueError(f"Check first divergences {observed} vs {first}")
    (BASE / "report.json").write_text(json.dumps(result, indent=2, ensure_ascii=False))
    print(BASE / "report.json")
    print(json.dumps({k: result[k] for k in ("all", "first", "actions", "other_counts")}, indent=2))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("check", "install", "run", "replay", "report"))
    action = parser.parse_args().action
    if action in ("install", "check"):
        prepare(action == "install")
    elif action == "run":
        subprocess.run([sys.executable, "-B", COPIED / "siege.py", "run", "field",
                        "ref", "w12", "heavy", "--keys", "83"], check=True)
    elif action == "replay":
        replay()
    else:
        report()
