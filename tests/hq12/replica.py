"""Supplemental HQ-12 diagnosis. Run from project root, after behavior.py.
check, install, run, report. Original A and B are always read-only.
C uses the A observer and scripts with B's macos.debug library only.
This script never changes the A/B decision made by behavior.py.
"""
import argparse
from collections import Counter
import fcntl
from itertools import combinations, zip_longest
import shutil
import subprocess
import sys
from unittest.mock import patch

sys.dont_write_bytecode = True
import behavior as b
from behavior import require

DEBUG = "native/bin/libaster.template_debug.dylib"
C = b.COPIED / "C"
A = b.COPIED / "A"
ORIGINAL = "w12"
VERIFY = b.verify
TARGET = b.target


def expected_c():
    a, bb = (b.identity(b.H / edition / "source") for edition in "AB")
    require(a[DEBUG] != bb[DEBUG], "expected distinct debug libraries")
    require("AsterSandSupport" not in (b.H / "A/source/scripts/red_canyon.gd").read_text(),
            "control must use A's SandStep")
    require("AsterSandSupport" in (b.H / "B/source/scripts/red_canyon.gd").read_text(),
            "unexpected candidate")
    return {**a, DEBUG: bb[DEBUG]}


def verify(project, edition):
    if edition == "AA":
        require(project == A, "wrong replica location")
        return VERIFY(project, "A")
    if edition != "C":
        return VERIFY(project, edition)
    require(project == C and C.resolve() == C, "unexpected C location")
    _, files, replay, info = b.files("A")
    require(b.read(C / "hq10-observer.json") == info, "wrong A fixture")
    require(b.harness().read_files(C) == files, "observer drift")
    require((C / "tests/wadi_replay.gd").read_text() == replay, "different replay")
    hashes = b.identity(C)
    require(hashes == expected_c(), "C must use only B's debug library on A")
    return hashes


def install():
    # A fresh source avoids copying running logs and observed state from A.
    with (b.H / "tmp/measurement.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        require(b.COPIED.resolve() == b.COPIED and (b.COPIED / "siege.py").read_text() == b.FIXTURE,
                "install behavior.py first")
        VERIFY(A, "A")
        VERIFY(b.COPIED / "B", "B")
        expected_c()
        if not C.exists():
            source, files, replay, info = b.files("A")
            b.w.control.copy(source, C)
            siege = b.w.control.load_file(b.COPIED / "siege.py")
            siege.install("C", "A")
            for name, text in files.items():
                (C / name).write_text(text)
            with (C / "tests/wadi_replay.gd").open("x") as f:
                f.write(replay)
            (C / siege.MANIFEST).write_text(b.json.dumps(info, indent=2))
            dest = C / DEBUG
            require(dest.resolve() == dest and dest.stat().st_nlink == 1, "unsafe library destination")
            shutil.copy2(b.H / "B/source" / DEBUG, dest)
        print("C", verify(C, "C"))


def target(edition, case, key, label):
    # The A heavy 83 pin remains in force. AA has its own output name in siege/A.
    if edition == "AA":
        require(label != ORIGINAL, "repeat needs its own label")
        return A, label
    return TARGET(edition, case, key, label)


def result(edition, case, key, label, launch=False):
    if edition in ("A", "B"):
        return b.load(edition, case, key, ORIGINAL)
    project, tag = target(edition, case, key, label)
    path = project / b.INSIDE / f"{tag}-{case}-{key}.json"
    if launch and not path.exists():
        require((b.COPIED / "siege.py").read_text() == b.FIXTURE, "wrong fixture")
        hashes = verify(project, edition)
        subprocess.run([sys.executable, "-B", b.COPIED / "siege.py", "run", project.name,
                        "ref", tag, case, "--keys", str(key)], check=True)
        b.save(path.with_suffix(".verified.json"), {"sha": b.sha(path), "identity": hashes})
    # Route only the extra labels in the Python reader. No game-side intervention.
    with patch.object(b, "target", target), patch.object(b, "verify", verify):
        field, stats = b.load(edition, case, key, label)
    require(field["meta"]["debug"], "C comparison requires the debug library")
    return field, stats


def id_record(row):
    return {**{k: row[k] for k in ("kind", "step", "time", "id")},
            "mod37": row["id"] % 37, "mod2": row["id"] % 2}


def input_record(row):
    return {k: row[k] for k in ("step", "time", "kind", "air", "origin")}


def id_changes(a, z):
    counts, first, offsets = Counter(), {}, Counter()
    for i, (x, y) in enumerate(zip(a["releases"], z["releases"], strict=True)):
        offsets[y["id"] - x["id"]] += 1
        for name, different in (("id", x["id"] != y["id"]),
                                ("mod37", (x["id"] - y["id"]) % 37 != 0),
                                ("mod2", (x["id"] - y["id"]) % 2 != 0),
                                ("flyer_mod2", x["air"] and y["air"] and (x["id"] - y["id"]) % 2 != 0),
                                ("release_input", input_record(x) != input_record(y))):
            counts[name] += int(different)
            if different and name not in first:
                show = input_record if name == "release_input" else id_record
                first[name] = {"index": i, "left": show(x), "right": show(y)}
    return {"counts": counts, "first": first, "common_id_deltas": offsets.most_common(5)}


def timeline(f, name):
    events = []
    for i, row in enumerate(f["releases"]):
        if name == "cross":
            events.extend([t, i, gate, x] for gate, (t, x) in enumerate(row["cross"]))
        elif name == "death" and "death" in row:
            events.append([row["death"], i, row["death_x"], row["source"], row["area"]])
        elif name == "stuck":
            events.extend([t, i, *detail] for t, *detail in row["stuck"])
    return sorted(events)


def earliest(left, right):
    for i, (x, y) in enumerate(zip_longest(left, right)):
        if x != y:
            return {"index": i, "left": x, "right": y}
    return None


def compare_fields(left, right):
    changes = b.delta(left, right)
    changes["examples"] = [{"path": row["path"], "left": row["A"], "right": row["B"]}
                           for row in changes["examples"]]
    return changes


def pair(a, z):
    left, right = b.parts(a), b.parts(z)
    diff = b.delta(left, right)
    first = {}
    groups = {"formation": ("sectors", "width", "carried", "kinds"),
              "losses": ("living", "losses", "real_live"), "weapons_service": ("base",),
              "combat": ("siege",), "weather": ("storm", "daylight", "range")}
    for x, y in zip(left["samples"], right["samples"], strict=True):
        if x == y:
            continue
        for name, keys in (("any", x.keys()), *groups.items()):
            if name in first:
                continue
            changes = compare_fields({k: x[k] for k in keys}, {k: y[k] for k in keys})
            if changes["different"]:
                first[name] = {"step": x["step"], "time": x["time"], "changes": changes}
    return {"ids": id_changes(a, z), "settings": compare_fields(left["settings"], right["settings"]),
            "events": compare_fields(a["events"], z["events"]),
            "first_transition": earliest(a["transitions"], z["transitions"]),
            "first_sample_differences": first,
            "first_actor_events": {name: earliest(timeline(a, name), timeline(z, name))
                                   for name in ("cross", "death", "stuck")},
            "first_ground_entry": earliest(left["siege/ground_entries"], right["siege/ground_entries"]),
            "first_destruction": earliest(a["siege"]["destroyed"], z["siege"]["destroyed"]),
            "different_behavior_leaves": diff["different"]}


def report(case, key, label):
    runs = {e: result(e, case, key, label) for e in ("A", "AA", "C", "B")}
    summary = {"case": case, "key": key, "diagnostic_only": True, "runs": {}, "pairs": {}}
    for e, (field, stats) in runs.items():
        require(field["meta"]["debug"], "expected debug for all runs")
        summary["runs"][e] = {**stats, "seeded": field["meta"]["seeded"],
            "first_release": id_record(field["releases"][0]), "transitions": field["transitions"],
            "first_strike": field["siege"]["first_strike"], "first_wall_strike": field["siege"]["first_wall_strike"]}
        print(e, "first", summary["runs"][e]["first_release"], "losses", stats["losses"],
              "turret", stats["turret_total"], "core", stats["core_damage"], "BO", stats["bo_awards"])
    for x, y in combinations(runs, 2):
        data = pair(runs[x][0], runs[y][0])
        summary["pairs"][x + "-" + y] = data
        sample = data["first_sample_differences"].get("any", {})
        print(x, y, data["ids"]["counts"], "first sample", sample.get("step"),
              "different leaves", sum(data["different_behavior_leaves"].values()))
    path = b.BASE / f"replica-{label}-{case}-{key}.json"
    b.save(path, summary)
    print("Supplement only, original A/B gate unchanged:", path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("check", "install", "run", "report"))
    parser.add_argument("--key", type=int, choices=(83, 71), default=83)
    parser.add_argument("--case", choices=("heavy", "mixed"), default="heavy")
    parser.add_argument("--edition", choices=("AA", "C"), help="run a single additional siege")
    parser.add_argument("--label", type=b.token, default="rep1")
    x = parser.parse_args()
    if x.label == ORIGINAL or (x.edition and x.action != "run"):
        parser.error("reserve w12 for originals and use --edition only for run")
    if x.action == "install":
        install()
    elif x.action == "report":
        report(x.case, x.key, x.label)
    elif x.action == "check":
        for edition in ("A", "B"):
            field, stats = result(edition, x.case, x.key, x.label)
            print(edition, stats["path"], id_record(field["releases"][0]))
        print("C expected", expected_c())
        if C.exists():
            verify(C, "C")
    else:
        for edition in ((x.edition,) if x.edition else ("AA", "C")):
            field, stats = result(edition, x.case, x.key, x.label, launch=True)
            print(edition, stats["path"], id_record(field["releases"][0]), flush=True)


if __name__ == "__main__":
    main()
