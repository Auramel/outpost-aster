"""One disposable tree per measurement. Run from an imported checkout on macOS."""
import argparse
import fcntl
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
HQ = ROOT / ".tools/tmp/hq11"
sys.path.insert(0, str(ROOT / "tests"))
import release_probe
import hq10_report

PARTS = ("assets", "default_bus_layout.tres", "export_presets.cfg", "project.godot",
         "native", "scenes", "scripts", "tests", ".godot")


def copy(source, destination):
    if destination.exists() or not destination.resolve().is_relative_to(HQ):
        raise FileExistsError(destination)
    subprocess.run(["cp", "-cR", source, destination], check=True)


def setup():
    HQ.mkdir(parents=True)
    for folder in ("tmp", "tools", "world", "A/source"):
        (HQ / folder).mkdir(parents=True)
    (HQ / "sha").write_bytes(subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT))
    for part in PARTS:
        copy(ROOT / part, HQ / "A/source" / part)
    copy(HQ / "A/source", HQ / "world/source")
    # Use only the reference branch of the old harness. No movement patches.
    shutil.copyfile(ROOT / "tests/hq10/tools/probe.py", HQ / "tools/probe.py")
    (HQ / "variant").write_text("control\n")


def baseline():
    for label, cases in (("a1", ["heavy", "mixed", "ordinary", "h500", "--build"]),
                         ("a2", ["mixed", "heavy", "h500", "ordinary"])):
        subprocess.run([sys.executable, "-B", HQ / "tools/probe.py", "A", label, *cases], check=True)
    summarize()


def summarize():
    folder = HQ / "A/results"
    paths = [folder / f"{label}-{case}.log" for label in ("a1", "a2") for case in hq10_report.CASES]
    stats = hq10_report.summary(paths, "ref", 71, 16)
    for path, row in zip(paths, stats["rows"], strict=True):
        if row["case"] in ("ordinary", "h500"):
            frames = next(json.loads(line.split(" ", 3)[-1]) for line in path.read_text().splitlines()
                          if line.startswith("SIEGE FRAMES approach "))
            gap = peak = 0.
            for frame in frames:
                gap += frame[1] / 1e6 - frame[2] / 60.
                peak = max(peak, gap)
            row["max_lag"] = round(peak, 6)
        else:
            field = json.loads(path.with_name(path.stem + "-field.json").read_text())
            w = field["native"]["window"]
            row["issued"] = field["issued"]
            row["event_peak"] = w["peak_event_live"]
            row["active_peak"] = w["peak_active"]
            samples = [s for s in field["samples"] if w["start"]["clock"] - .001 <= s["time"] <= w["end"]["clock"] + .001]
            for k in ("frustum", "los", "weather"):
                row[k] = max(sum(zone[k] for zone in s["sectors"]) for s in samples)
    (HQ / "reference.json").write_text(json.dumps(stats, indent=2, ensure_ascii=False))
    for row in stats["rows"]:
        print(row["run"], row["normalized"], row["step_ms"], row["max_lag"], row["fps"])


def load_file(path):
    spec = importlib.util.spec_from_file_location(path.stem, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def observe():
    # The six observer hooks support the unmodified A. Only use ref mode.
    dst = HQ / "siege"
    copy(ROOT / "tests/hq10/siege", dst)
    copy(HQ / "A/source", dst / "field")
    siege = load_file(dst / "siege.py")
    siege.install("field", "A")
    project = dst / "field"
    field = project / "tests/horde_field.gd"
    bug = project / "scripts/bug.gd"
    s = field.read_text()
    s = siege.splice(s, "\t_siege_begin()\n", "\t_siege_begin()\n\t_h11_begin()\n")
    s = siege.splice(s, "\t_siege_finish()\n", "\t_siege_finish()\n\t_h11_finish()\n")
    s = siege.splice(s, "\t\t_siege_tick()\n", "\t\t_siege_tick()\n\t\t_h11_tick()\n")
    s = siege.splice(s, "\tvar record: Dictionary = live[id]\n\tvar row: Dictionary = record.row\n\t_cross(record, bug.global_position)",
                     "\t_h11_loss(bug)\n\tvar record: Dictionary = live[id]\n\tvar row: Dictionary = record.row\n\t_cross(record, bug.global_position)")
    field.write_text(s + (HERE / "field.gd.inc").read_text())
    s = bug.read_text()
    for phase, anchor in (("pre", "\t_siege_walk_target = Vector3.INF\n"),
                          ("post", "\t_siege_ticks += 1\n"), ("external", "\t_siege_external += 1\n")):
        s = siege.splice(s, anchor, anchor + f'\tif absf(global_position.z - 129.01) < 6. and absf(global_position.x + 34.45) < 6.:\n\t\tget_tree().call("_h11_floor", self, "{phase}", _siege_slide)\n')
    bug.write_text(s)
    manifest = project / siege.MANIFEST
    info = json.loads(manifest.read_text())
    info["after"] = siege.digests(siege.read_files(project))
    manifest.write_text(json.dumps(info, indent=2))


def profile(label, repeat):
    # The candidate, if any, must have a different folder and label.
    from hq11.queries.profile_a import instrument
    release_probe.ROOT = HQ / "A/source"
    release_probe.OUT = HQ / "queries/results"
    release_probe.OUT.mkdir(parents=True, exist_ok=True)
    folder = HQ / "queries/bench"
    if not folder.exists():
        release_probe.build(folder, instrument)
    for case in ("heavy", "mixed"):
        print("Profiling", case, label, flush=True)
        args = ("--hq11-repeat",) if repeat else ()
        status = release_probe.run(folder, case, label, extra_args=args)
        log = release_probe.OUT / f"{label}-{case}.log"
        output = log.read_text()
        if status or "ERROR:" in output or "HQ11_QUERY " not in output:
            raise RuntimeError(log)
        f = json.loads(log.with_name(log.stem + "-field.json").read_text())
        hq10_report.roster(f)
        print(hq10_report.report(log), flush=True)


def reach():
    from hq11.queries.profile_a import once
    release_probe.ROOT = HQ / "A/source"
    target = HQ / "reach"
    release_probe.OUT = target / "results"
    release_probe.OUT.mkdir(parents=True, exist_ok=True)

    def install(project):
        path = project / "scripts/assault.gd"
        text = once(path.read_text(), "\tenemies.append(bug)", "\tenemies.append(bug)\n\th11_spawned += 1")
        path.write_text(text + "\nvar h11_spawned := 0\n")
        for script, method, camera in [("siege_timing", "_window", "game.player.eye"),
                                       ("horde_field", "_native_window", "eye")]:
            path = project / (script + ".gd")
            s = path.read_text()
            start = s.index("func " + method + "(")
            anchor = "\twhile assault.elapsed < until and not game.lost:\n\t\tawait RenderingServer.frame_post_draw"
            insert = ("\tvar h11_next := until - 16.\n" + anchor +
                      "\n\t\tif until >= 16. and assault.elapsed >= h11_next and h11_next < until - .01:" +
                      f"\n\t\t\t_h11_population({camera})\n\t\t\th11_next += 2.")
            path.write_text(s[:start] + once(s[start:], anchor, insert) + (HERE / "reach.gd.inc").read_text())

    bench = target / "bench"
    if not bench.exists():
        release_probe.build(bench, install)
    for case in release_probe.CASES:
        status = release_probe.run(bench, case, "reach")
        log = release_probe.OUT / f"reach-{case}.log"
        output = log.read_text()
        rows = [json.loads(line.split(" ", 2)[2]) for line in output.splitlines() if line.startswith("HQ11 POPULATION ")]
        start = {"ordinary": 162, "h500": 141, "mixed": 231, "heavy": 521}[case]
        if (status or "ERROR:" in output or len(rows) != 8
                or any(abs(row["clock"] - start - i * 2) > .3 for i, row in enumerate(rows))
                or any(not 0 <= row["in_view_hit"] <= row["aim_hit"] <= row["registered"] <= row["live"]
                       <= row["spawned"] for row in rows)):
            raise RuntimeError(log)
        hq10_report.report(log)
        print(case, {k: max(r[k] for r in rows) for k in rows[0]}, flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["setup", "baseline", "summarize", "observe", "profile", "repeat", "reach"])
    args = parser.parse_args()
    if args.action == "setup":
        setup()
        return
    os.environ["TMPDIR"] = str(HQ / "tmp")
    if args.action == "baseline":
        baseline()
    elif args.action == "summarize":
        summarize()
    elif args.action == "observe":
        observe()
    else:
        with (HQ / "tmp/measurement.lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            if args.action == "reach":
                reach()
            else:
                profile(args.action, args.action == "repeat")


if __name__ == "__main__":
    main()
