"""Serial G15 and stage 8.1 Release windows. Run from the project root.

First prepare the reference with garrison_measure.py people81 build smoke.
Run stage81_series.py people81 core field idle small. For a separate, updated
production tree use stage81_series.py answer81 build core field idle small
--candidate. Each plot can be interrupted between launches and resumed.
"""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import time

import garrison_measure as gm
import stage8

ROOT = gm.ROOT
KEYS = (71, 83, 101)
PROFILES = ("low", "high")
ALL = ("A", "B0", "B15", "Bsim", "B19")
GRID = {
    "core": (("ground", "air"), (1500, 3000)),
    "field": (("mixed", "heavy"), (1500, 3000)),
    "idle": (("empty", "open", "inside"), (0,)),
    "small": (("ground", "air"), (500,)),
    "metal": (("ground", "air", "heavy"), (1500, 3000)),
}


def sequence(group, candidate):
    cases, sizes = GRID[group]
    # Keep the five-way attribution on the controlled grid. In a field
    # match losses, deliveries and target selection diverge naturally.
    # Measure that gameplay path with the full team on both revisions.
    variants = ALL if group == "core" else ("B19",)
    if group == "idle":
        variants = ("B0", "B19")
    if candidate and group == "core":
        variants = ("B0", "B19")
    keys = KEYS
    if group == "metal":
        keys = (71,)
        variants = ("B19",) if candidate else ("B0", "B19")
    for offset, key in enumerate(keys):
        order = variants[offset:] + variants[:offset]
        for case in cases:
            for n in sizes:
                for q in PROFILES:
                    for member in order if q == "low" else order[::-1]:
                        yield member, q, case, n, key


def write_json(path, data):
    tmp = path.with_suffix(".partial")
    tmp.write_text(json.dumps(data, ensure_ascii=False, indent=1) + "\n")
    tmp.replace(path)


def source_info():
    return dict(tool=gm.digest(Path(gm.probe.ENGINE)), harness=gm.harness(),
                sources=gm.fingerprint(ROOT), driver=gm.digest(Path(__file__)))


def build_candidate(folder):
    stage8.wait_for_idle()
    info = source_info()
    pack = folder / "B0/pack"
    gm.probe.build(pack, gm.instrument, disposable=True)
    if source_info() != info:
        raise ValueError("Source changed during export")
    app = pack / "Measure.app"
    library = app / "Contents/Frameworks/libaster.template_release.dylib"
    subprocess.run(["codesign", "--verify", "--strict", library], check=True)
    info["pack"] = gm.package(app)
    copy = folder / "B19/pack"
    copy.mkdir(parents=True)
    subprocess.run(["cp", "-cR", app, copy], check=True)
    write_json(folder / "candidate.json", info)


def verify(folder, candidate):
    if not candidate:
        gm.verify_export(folder)
        return
    info = json.loads((folder / "candidate.json").read_text())
    pack = info.pop("pack")
    if info != source_info():
        raise ValueError("Candidate code, driver or tools changed")
    for variant in ("B0", "B19"):
        app = folder / variant / "pack/Measure.app"
        if app.resolve() != app or gm.package(app) != pack:
            raise ValueError(app)


def transient(folder):
    # Reject the entire attempt. Only retry an interrupted timing/focus window.
    for log in folder.rglob("*.log"):
        text = log.read_text(errors="replace")
        if any(t in text for t in ("SCRIPT ERROR", "WARNING:", "ERROR:", "still in use at exit", "leaked at exit")):
            return False
    for log in folder.rglob("*.log"):
        for line in log.read_text(errors="replace").splitlines():
            if line.startswith("CPU_RANGE ") and not json.loads(line[10:])[1]:
                return True
    for file in folder.rglob("*.json"):
        data = json.loads(file.read_text())
        if not isinstance(data, dict):
            continue
        w = data.get("native", {}).get("window", {}) if isinstance(data.get("native"), dict) else {}
        if data.get("focus_losses") or data.get("lost_focus") or w.get("focused") is False:
            return True
        if data.get("steps") == 960 and abs(data.get("seconds", 16) - 16) > .2:
            return True
        if w.get("ticks") == 960 and abs(w["seconds"] - 16) > .2:
            return True
    return False


def measure(folder, group, candidate):
    name = "v81" + group
    trace = group == "metal"
    plan = list(sequence(group, candidate))
    spec = folder / (name + "-spec.json")
    expected = {"plan": [list(x) for x in plan], "driver": gm.digest(Path(__file__)),
                "inputs": gm.digest(folder / ("candidate.json" if candidate else "inputs.json"))}
    if not spec.exists():
        write_json(spec, expected)
    if json.loads(spec.read_text()) != expected:
        raise ValueError("Series changed")
    manifest = folder / (name + ".json")
    done = json.loads(manifest.read_text()) if manifest.exists() else {}
    rows = []
    for index, (member, quality, case, n, key) in enumerate(plan):
        label = f"{quality}_{case}_{n}_{key}"
        item = member + "/" + label
        os.environ["ASTER_CREW"] = member
        field = case in ("mixed", "heavy")
        part = f"{label}-{case}-field.json" if field else label + "/result.json"
        for attempt in range(3):
            fresh = item not in done
            if fresh:
                gm.space(folder, 18 if trace else 6)
                tag = name + "-" + str(time.time_ns())
            else:
                tag = Path(done[item]).parts[1]
            path = folder / member / tag / part
            if (not tag.startswith(name + "-") or not tag[len(name)+1:].isdecimal() or
                    path.resolve() != path or (not fresh and folder / done[item] != path)):
                raise ValueError(path)
            run = folder / member / tag
            try:
                if fresh:
                    if run.exists():
                        raise FileExistsError(run)
                    stage8.trial(member, tag, quality, case, n, key, trace=trace)
                row = gm.sample(path, member, trace)
                if (row["quality"], row["case"], row["n"], row["key"], row["build"]) != (quality, case, n, key, member):
                    raise ValueError(path)
                if rows and rows[0]["machine"] != row["machine"]:
                    raise ValueError("Host changed")
                if trace:
                    gm.verify_trace(run / (label+"-"+case+"-metal" if field else label), row)
            except (ValueError, RuntimeError) as exc:
                if not fresh or attempt == 2 or not transient(run):
                    raise
                print("REJECTED", item, tag, str(exc)[:240], flush=True)
                time.sleep(8)
                continue
            if fresh:
                done[item] = str(path.relative_to(folder))
                write_json(manifest, done)
                print("ACCEPTED", index+1, len(plan), item, round(row["fps"], 2), round(row["low"], 2),
                      "steps", row["steps"], round(row["seconds"], 4), flush=True)
            rows.append(row)
            break
    if len(done) != len(plan) or len(rows) != len(plan):
        raise ValueError("Incomplete manifest")
    verify(folder, candidate)
    gm.compare(folder, rows, ("metal-" if trace else "") + name)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("name")
    parser.add_argument("groups", nargs="+", choices=("build", *GRID))
    parser.add_argument("--candidate", action="store_true")
    args = parser.parse_args()
    folder = gm.BASE / args.name
    if not args.name.isidentifier() or folder.resolve() != folder or args.name in ("A", "B"):
        parser.error("Use a new local directory")
    if "build" in args.groups and not args.candidate:
        parser.error("Use the original garrison_measure.py for the reference")
    stage8.D = folder
    with gm.measurement_slot(args.groups):
        folder.mkdir(parents=True, exist_ok=True)
        os.environ["TMPDIR"] = os.environ["OA_TASK_DIR"]
        for group in args.groups:
            if group == "build":
                build_candidate(folder)
            else:
                verify(folder, args.candidate)
                measure(folder, group, args.candidate)


if __name__ == "__main__":
    main()
