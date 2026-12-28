"""Diagnostic input control, separate from behavior.py and its acceptance gates.
From root: inputs.py check, install, run, report. Default tape A, heavy 83.
--tape D is the reverse control in its own tree. No ID or RNG substitution.
"""
import argparse
import fcntl
import json
from itertools import combinations
from pathlib import Path
import sys
from unittest.mock import patch

sys.dont_write_bytecode = True
import behavior as b
from behavior import require

LABEL = {"A": "w12", "D": "d12"}
BASE = b.H / "inputs"
CASES = [(case, key) for key in (83, 71) for case in ("heavy", "mixed")]
EXTRA = ("scripts/flying_bug.gd", "scripts/assault.gd", "scripts/horde.gd", "scripts/horde_ground.gd",
         "scripts/horde_air.gd", "scripts/special_flyer.gd")
AIR = {"TRANSPORTER", "FLYER", "KAMIKAZE", "THUNDERWING"}

# setup and release have separate cursors. No search for a convenient matching actor.
# Every setup is checked again by actual ID and generation at its own signal.
OBSERVER = """
var _in_rows: Array = []
var _in_next := 0
var _in_seen := {}
var _in_audit: Array = []

func _in_fail(reason: String) -> void:
	push_error("HQ12 input mismatch at setup %d release %d: %s" % [_in_next, _in_audit.size(), reason])
	quit(2)

func _in_phase(bug: AsterBug) -> float:
	var uid := bug.get_instance_id()
	if _in_next >= _in_rows.size() or _in_seen.has(uid):
		_in_fail("extra or reused object")
		return 0.
	var row: Array = _in_rows[_in_next]
	if int(row[1]) != Engine.get_physics_frames() or row[2] != Kind.keys()[bug.kind] or bug.generation != 1 or bool(row[3]) != (bug is AsterFlyingBug):
		_in_fail("setup frame, kind, generation or air class " + str([row, Engine.get_physics_frames(), Kind.keys()[bug.kind], bug.generation, bug is AsterFlyingBug]))
		return 0.
	_in_seen[uid] = _in_next
	_in_next += 1
	return float(row[4])

func _in_side(bug: AsterBug) -> float:
	var i := int(_in_seen.get(bug.get_instance_id(), -1))
	if i < 0 or not bool(_in_rows[i][3]) or i != _in_next - 1:
		_in_fail("unmatched flyer")
		return 0.
	return float(_in_rows[i][5])

func _in_emit(bug: AsterBug, background: bool) -> void:
	var uid := bug.get_instance_id()
	var i := int(_in_seen.get(uid, -1))
	if i < 0:
		_in_fail("missing setup")
		return
	var row: Array = _in_rows[i]
	var side := 0.
	if bug is AsterFlyingBug:
		side = (bug as AsterFlyingBug)._turn_side
	var carrier := -1
	if is_instance_valid(bug.transport):
		carrier = int(_in_seen.get(bug.transport.get_instance_id(), -2))
	if int(row[0]) != _in_audit.size() or int(row[1]) != Engine.get_physics_frames() or row[2] != Kind.keys()[bug.kind] or bug.generation != 1 or bug._phase != float(row[4]) or side != float(row[5]) or background != bool(row[6]) or carrier != int(row[7]):
		_in_fail("release order, frame, kind, generation, inputs, seed or carrier " + str([row, Engine.get_physics_frames(), Kind.keys()[bug.kind], bug.generation, bug._phase, side, background, carrier]))
		return
	_in_audit.append([i, uid, bug.generation, Engine.get_physics_frames(), Kind.keys()[bug.kind], bug._phase, side, background, carrier])

func _in_finish() -> void:
	if _in_next != _in_rows.size() or _in_audit.size() != _in_next:
		_in_fail("incomplete tape")
		return
	var handle := FileAccess.open(out + ".inputs", FileAccess.WRITE)
	handle.store_string(JSON.stringify(_in_audit))
	handle.close()
"""


def original(e, case, key):
    return b.load(e, case, key, LABEL[e])


def contract(project):
    # Original field files do not record generation or setup. Check their actual
    # source contract before inferring first generation and reversing passenger pairs.
    def ordered(name, *anchors):
        source = (project / "scripts" / name).read_text()
        start = 0
        for anchor in anchors:
            start = source.index(anchor, start) + len(anchor)
    ordered("assault.gd", "static func make_bug(", "bug = AsterBug.new()", "return bug",
            "func spawn_enemy(", "var bug := make_bug(kind)", "bug.setup(_game, kind, formation_offset)")
    ordered("bug.gd", "var generation := 0:", "func setup(", "generation += 1",
            "_phase = float(get_instance_id() % 37)", "_stride_phase = fmod(_phase")
    ordered("flying_bug.gd", "super.setup(game, enemy_kind, formation_offset)",
            "_turn_side = -1.0 if get_instance_id() % 2 == 0 else 1.0")
    ordered("horde_ground.gd", "var bug := a.spawn_enemy(", "h._register(bug)")
    ordered("horde_air.gd", "f.passenger = f.kind == K.TRANSPORTER", ".carry_from_nest(ground)")
    ordered("horde.gd", "_front.dispatch(self, now)", "_flight_tick(now)",
            "var flyer := _assault.spawn_enemy(flight.origin, flight.kind)",
            "passenger = _assault.spawn_enemy(flight.origin,Kind.GROUND)", "_register(passenger)", "_register(flyer)")


def inputs(field):
    return [[x[k] for k in ("kind", "air", "step", "time", "origin")] for x in field["releases"]]


def sequence(field, case):
    meta = field["meta"]
    seeded = meta["seeded"]
    heavy = case == "heavy"
    require([kind for _, kind in seeded] == (["SUPER_TANK"] if heavy else []), "unexpected seed")
    require(field["observed_background"] == ({"SUPER_TANK": 1} if heavy else {}), "unmapped background")
    rows = field["releases"]
    require(len(rows) == 1500 and len(b.actors(field)) == len(rows) + len(seeded), "reused actor")
    # Seed is created at the end of warmup, in the same frame the simulation
    # clock is set to start. Every recorded release must imply the same offset.
    offset = round(meta["warmup"] * 60) + 1
    require(all(x["step"] - round((x["time"] - meta["start"]) * 60) == offset for x in rows),
            "ambiguous frame origin")
    require([x["step"] for x in rows] == sorted(x["step"] for x in rows), "out of order")
    # The background is created on the physics_frame signal before the
    # assault timer is advanced in _physics_process. Its phase precedes
    # the first simulation update. Verify the frame against this offset.
    emit = [[uid, kind, offset + 1, False, True] for uid, kind in seeded]
    emit.extend([x["id"], x["kind"], x["step"], x["air"], False] for x in rows)
    order = list(range(len(emit)))
    carriers = {}
    for i, (uid, kind, step, air, background) in enumerate(emit):
        require((kind in AIR) == air, "wrong actor class")
        if kind == "TRANSPORTER":
            require(i > 0 and emit[i-1][1:3] == ["GROUND", step] and
                    rows[i-1-len(seeded)]["carried"] and order[i-1] == i-1, "ambiguous passenger")
            # Creation is flyer then passenger. Signals are passenger then flyer.
            order[i-1], order[i] = i, i-1
            carriers[i-1] = i-1
    require(len(carriers) == (0 if heavy else 60), "unexpected transport roster")
    tape = []
    for index in order:
        uid, kind, step, air, bg = emit[index]
        tape.append([index, step, kind, air, uid % 37, (1 if uid % 2 else -1) if air else 0,
                     bg, carriers.get(index, -1)])
    return tape, emit


def build_tape(donor, case, key):
    f, stats = original(donor, case, key)
    other, _ = original("D" if donor == "A" else "A", case, key)
    require(inputs(f) == inputs(other), "A and D releases differ before replay")
    rows, _ = sequence(f, case)
    alt, _ = sequence(other, case)
    require([r[:4]+r[6:] for r in rows] == [r[:4]+r[6:] for r in alt], "different setup mapping")
    return {"case": case, "key": key, "donor": donor, "sha": b.sha(Path(stats["path"])), "rows": rows}


def patched(source):
    siege = b.harness()
    splice = siege.splice
    files = siege.read_files(source)
    bug, field, flyer = "scripts/bug.gd", "tests/horde_field.gd", "scripts/flying_bug.gd"
    files[bug] = splice(files[bug], "_phase = float(get_instance_id() % 37)",
                        '_phase = float(get_tree().call("_in_phase", self))')
    files[flyer] = splice((source / flyer).read_text(), "_turn_side = -1.0 if get_instance_id() % 2 == 0 else 1.0",
                          '_turn_side = float(get_tree().call("_in_side", self))')
    s = splice(files[field], "\tseed(key)\n", '''	var tape_case := "heavy" if mode == "storm" else "mixed"
	var tape: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/inputs-%s-%d.json" % [tape_case, key]))
	if int(tape.key) != key or tape.case != tape_case:
		_in_fail("wrong tape")
		return
	_in_rows = tape.rows
	seed(key)
''')
    s = splice(s, "\tbg_seeded.append(", "\t_in_emit(actor, true)\n\tbg_seeded.append(")
    s = splice(s, "func _release(bug: AsterBug) -> void:\n",
               "func _release(bug: AsterBug) -> void:\n\t_in_emit(bug, false)\n")
    files[field] = splice(s, "\t_h11_finish()\n", "\t_h11_finish()\n\t_in_finish()\n") + OBSERVER
    return files


def project(donor, edition):
    return BASE / donor / "siege" / edition


def tape_name(case, key):
    return f"tests/inputs-{case}-{key}.json"


def source_files(edition):
    source = b.COPIED / edition
    b.verify(source, edition)
    contract(source)
    raw = b.H / edition / "source"
    for name in EXTRA:
        if name != "scripts/special_flyer.gd":
            require(b.sha(raw / name) == b.sha(source / name), f"unexpected observer drift {name}")
    files = patched(source)
    info = b.read(source / "hq10-observer.json")
    info["after"] = b.harness().digests({f: files[f] for f in b.harness().FILES})
    return source, files, info


def verify(donor, edition):
    p = project(donor, edition)
    require(p.resolve() == p, "unsafe fixture")
    source, files, info = source_files(edition)
    require(b.read(p / "hq10-observer.json") == info, "changed manifest")
    for name, text in files.items():
        require((p / name).read_text() == text, f"changed observer {name}")
    for name in EXTRA:
        if name not in files:
            require(b.sha(p / name) == b.sha(source / name), f"changed spawn script {name}")
    identity = b.identity(p)
    require(identity == b.identity(source), "changed binary or map")
    return {**identity, **b.harness().digests(files)}


def install(donor):
    require(BASE.resolve() == BASE, "unsafe experiment root")
    with (b.H / "tmp/measurement.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        tapes = {tape_name(*k): build_tape(donor, *k) for k in CASES}
        for e in LABEL:
            source, files, info = source_files(e)
            p = project(donor, e)
            require(p.resolve() == p, "unsafe destination")
            if not p.exists():
                p.mkdir(parents=True)
                # Copy the imported fixture without any .tools logs or captures.
                with patch.object(b.w.control, "HQ", BASE):
                    for part in b.w.control.PARTS:
                        b.w.control.copy(source / part, p / part)
                for name, text in files.items():
                    dest = p / name
                    require(dest.resolve() == dest and dest.stat().st_nlink == 1, "linked script")
                    dest.write_text(text)
                b.save(p / "hq10-observer.json", info)
            verify(donor, e)
            for name, tape in tapes.items():
                b.save(p / name, tape)
            print("verified", p)


def validate_roundtrip(field, donor_field, case, rows, audit):
    require(inputs(field) == inputs(donor_field), "release times, positions, types or order changed")
    _, emit = sequence(field, case)
    require(len(audit) == len(rows) == len(emit), "incomplete audit")
    changed = {"id": 0, "phase": 0, "turn": 0}
    _, ref = sequence(donor_field, case)
    for i, row in enumerate(rows):
        j, step, kind, air, phase, side, bg, carrier = row
        uid = emit[j][0]
        require(audit[j] == [i, uid, 1, step, kind, phase, side, bg, carrier], f"unbound setup {i}")
        require(ref[j][0] % 37 == phase and (not air or (1 if ref[j][0] % 2 else -1) == side),
                "input differs from donor")
        changed["id"] += uid != ref[j][0]
        changed["phase"] += uid % 37 != phase
        changed["turn"] += air and (1 if uid % 2 else -1) != side
    return changed


def replay(donor, e, case, key, label, launch):
    p = project(donor, e)
    path = p / b.INSIDE / f"{label}-{case}-{key}.json"
    audit = Path(str(path) + ".inputs")
    tape = build_tape(donor, case, key)
    tape_path = p / tape_name(case, key)
    require(b.read(tape_path) == tape, "input changed")
    hashes = verify(donor, e)
    if launch and not path.exists():
        with (b.H / "tmp/measurement.lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            # Original HQ-10 driver, same fixed FPS, same ref command and checks.
            siege = b.harness()
            siege.HERE = p.parent
            siege.run(e, "ref", label, case, key)
            b.save(path.with_suffix(".input-proof.json"), {"audit": b.sha(audit), "tape": b.sha(tape_path)})
            b.save(path.with_suffix(".verified.json"), {"sha": b.sha(path), "identity": hashes})
    proof = b.read(path.with_suffix(".input-proof.json"))
    require(proof == {"audit": b.sha(audit), "tape": b.sha(tape_path)}, "audit changed")
    # Keep behavior.load's provenance and all siege gates. Only redirect the
    # diagnostic tree and its independently verified script/binary identity.
    with patch.object(b, "target", lambda *_: (p, label)), patch.object(b, "verify", lambda *_: hashes):
        field, stats = b.load("input-" + e, case, key, label)
    src, _ = original(donor, case, key)
    stats["input_changes"] = validate_roundtrip(field, src, case, tape["rows"], b.read(audit))
    stats["input_audit"] = str(audit)
    stats["input_source"] = tape["sha"]
    print(e, "tape", donor, case, key, stats["input_changes"], stats["losses"], flush=True)
    return field, stats


def report(donor, case, key, label):
    runs = {e: original(e, case, key) for e in LABEL}
    for e in LABEL:
        runs[e + "_replay"] = replay(donor, e, case, key, label, False)
    result = {"diagnostic_only": True, "donor": donor, "case": case, "key": key,
              "runs": {k: v[1] for k, v in runs.items()}, "pairs": {}}
    parts = {k: b.parts(f) for k, (f, _) in runs.items()}
    for x, y in combinations(runs, 2):
        a, sa = runs[x]
        z, sz = runs[y]
        diff = b.delta(parts[x], parts[y])
        diff["left"] = x
        diff["right"] = y
        diff["exact_ray_survey_equal"] = sa["h11"]["survey"] == sz["h11"]["survey"]
        if case == "heavy":
            diff["wadi"] = b.trace_check(a, z, [sa["path"], sz["path"]])
        diff["equal"] = not diff["different"] and not diff.get("wadi", {}).get("different")
        result["pairs"][x + "-" + y] = diff
        print(x, y, "equal", diff["equal"], diff["different"], "exact survey", diff["exact_ray_survey_equal"])
    path = BASE / donor / f"{label}-{case}-{key}.json"
    b.save(path, result)
    print("Diagnostic only, original A/D decision unchanged:", path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("check", "install", "run", "report"))
    parser.add_argument("--case", choices=("heavy", "mixed"), default="heavy")
    parser.add_argument("--key", type=int, choices=(83, 71), default=83)
    parser.add_argument("--tape", choices=tuple(LABEL), default="A")
    parser.add_argument("--edition", choices=tuple(LABEL))
    parser.add_argument("--label", type=b.token, default="inputs")
    x = parser.parse_args()
    if x.edition and x.action != "run":
        parser.error("--edition only selects a single replay with run")
    if x.action == "check":
        for e in LABEL:
            source_files(e)
        for case, key in CASES:
            tape = build_tape(x.tape, case, key)
            print(case, key, "donor", x.tape, "setups", len(tape["rows"]),
                  "passenger pairs", sum(row[7] >= 0 for row in tape["rows"]))
    elif x.action == "install":
        install(x.tape)
    elif x.action == "run":
        for e in ([x.edition] if x.edition else LABEL):
            replay(x.tape, e, x.case, x.key, x.label, True)
    else:
        report(x.tape, x.case, x.key, x.label)


if __name__ == "__main__":
    main()
