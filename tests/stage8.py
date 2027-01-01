"""Matched macOS Release runs. Builds are isolated under .tools/tmp/stage8/."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import time

import release_probe as probe
import swarm_scale as scale
from swarm_battle import run, wait_for_idle
from swarm_march import trace_window

D = probe.ROOT / ".tools/tmp/stage8"


def guard(parser, expected, *labels):
    for name in labels:
        if not name or Path(name).name != name or name in (".", "..") or (D / name).resolve() != D / name:
            parser.error("Use a local stage8 directory name")
    sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
    from oa_workspace import supervise
    supervise("stage8", expected)


def instrument(project, *, soak=False):
    scale.instrument(project)
    for name in ("swarm_battle", "swarm_march"):
        path = project / "scripts" / (name + ".gd")
        text = path.read_text()
        var = "frame_times" if name == "swarm_battle" else "frames"
        text = text.replace(var + ".sort()", 'print("RAW_US ", JSON.stringify(' + var + '))\n' +
                            ("\t" if name == "swarm_battle" else "\t\t") + var + ".sort()")
        path.write_text(text)
    if soak:
        return
    field = project / "horde_field.gd"
    field.write_text(field.read_text().replace('"draw_calls":Performance.get_monitor',
        '"prim":Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), "draw_calls":Performance.get_monitor'))
    idle = probe.ROOT / "tests/stage8_idle.gd"
    if idle.exists():
        (project / idle.name).write_bytes(idle.read_bytes())
        drive = project / "drive.gd"
        drive.write_text(drive.read_text().replace("var driver:", """if "--idle" in OS.get_cmdline_user_args():
		add_child(load("res://stage8_idle.gd").new())
		return
	var driver:"""))

    # Mark the exact CPU samples ending on the same presented frames
    # as the wall-clock intervals, including frames with zero physics steps.
    for file, start, end in (
            ("scripts/swarm_battle.gd", "previous_frame = began", 'print("RAW_US "'),
            ("scripts/swarm_march.gd", "last_frame = begin", 'print("RAW_US "'),
            ("horde_field.gd", '_clock_edge("start")', '_clock_edge("end")'),
            ("stage8_idle.gd", "var begin := last", 'print("RAW_US "')):
        path = project / file
        lines = path.read_text().splitlines(keepends=True)
        for marker in (start, end):
            i, = (j for j, line in enumerate(lines) if line.lstrip().startswith(marker))
            indent = lines[i].removesuffix(lines[i].lstrip())
            lines.insert(i, indent + "get_tree().root.get_child(0).meter.cpu_edge()\n")
        path.write_text("".join(lines))
    drive = project / "drive.gd"
    meter = probe.ROOT / "tests/stage8_meter.gd"
    (project / meter.name).write_bytes(meter.read_bytes())
    drive.write_text(drive.read_text().replace('func _ready() -> void:', """var meter := preload("res://stage8_meter.gd").new()

func _ready() -> void:
	add_child(meter)"""))
    view = project / "scripts/swarm_runtime.gd"
    view.write_text(view.read_text().replace("dirty = false", "get_tree().root.get_child(0).meter.view_us += Time.get_ticks_usec() - frame_clock\n\t\tdirty = false"))
    march = project / "scripts/swarm_march.gd"
    march.write_text(march.read_text().replace('"min_m":slowest', '"draws":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), "prim":Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), "min_m":slowest'))


def trial(build, tag, quality, case, n, key, trace=False):
    pack = D / build / "pack"
    exe, = (pack / "Measure.app/Contents/MacOS").iterdir()
    low = quality == "low"
    extra = ["--trial-size", str(n), "--key", str(key)]
    folder = D / build / tag
    folder.mkdir(exist_ok=True)
    label = f"{quality}_{case}_{n}_{key}"
    path = folder / label
    probe.OUT = folder
    wait_for_idle()
    print(time.asctime(), build, tag, label, flush=True)
    if case in ("mixed", "heavy"):
        probe.run(pack, case, label, 16, field_seed=key, extra_args=["--native-swarm", "--trial-size", str(n)] +
                  (["--battle-low"] if low else []), trace=trace, trace_until_exit=True)
        base = folder / (label + "-" + case)
        data = json.loads(Path(str(base) + "-field.json").read_text())
        timing = json.loads(base.with_suffix(".json").read_text())
        w = data["native"]["window"]
        print("FIELD", w["fps"], w["low_1pct"], w["seconds"], timing.get("external_seconds"), flush=True)
        if (len(data["releases"]) != n or data["meta"]["wave_size"] != n or w["ticks"] != 960 or
                not w["focused"] or abs(w["seconds"] - 16) > .2 or abs(timing["external_seconds"] - 16) > .2):
            raise ValueError(base)
    elif case in ("ground", "air"):
        row = run(path, "load", trace, exe, low=low,
                  extra=extra + ["--air-steady" if case == "air" else "--ground-horde"], validate=scale.validate_combat)
        if not row or row["count"] != n or row["key"] != key or bool(row["roster"][1]) != (case == "air"):
            raise ValueError(path)
    else:
        scene(exe, path, case, n, key, low, trace)


def scene(exe, path, case, n, key, low, trace):
    path.mkdir()
    flags = ["--trial-size", str(n), "--key", str(key)]
    if case == "march":
        flags += ["--swarm-march"] + (["--march-low"] if low else [])
    else:
        flags += ["--native-swarm", "--idle", case] + (["--battle-low"] if low else [])
    if trace:
        flags.append("--march-trace")
    with trace_window(path, trace) as capture, (path / "scene.log").open("w") as log:
        proc = subprocess.Popen([exe, "--log-file", path / "scene.engine", "--disable-vsync", "--",
                                "--automated", *flags], env=dict(os.environ, ASTER_MARCH_DIR=str(path)),
                                stdout=log, stderr=subprocess.STDOUT)
        rss = []
        start = time.monotonic()
        try:
            while proc.poll() is None:
                if trace and capture.process is None and (path/"begin").exists():
                    capture.start(proc.pid, "10s")
                value = subprocess.run(["ps", "-o", "rss=", "-p", str(proc.pid)], capture_output=True, text=True).stdout.strip()
                if value:
                    rss.append([time.monotonic() - start, int(value)/1024])
                if time.monotonic() - start > 160:
                    raise TimeoutError(path)
                try:
                    proc.wait(timeout=1)
                except subprocess.TimeoutExpired:
                    pass
            if trace:
                gpu = capture.finish()
        finally:
            if proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait()
    text = (path / "scene.log").read_text()
    if proc.returncode or any(tag in text for tag in ("ERROR:", "WARNING:", "leaked", "still in use at exit")):
        raise RuntimeError(path)
    row = json.loads(text.split("MARCH RESULT ")[1].splitlines()[0])
    row["rss"] = rss
    if trace:
        row["metal"] = gpu
    (path / "result.json").write_text(json.dumps(row))
    print(row["fps"], row["seconds"], flush=True)
    if (row["steps"] != 960 or row["key"] != key or row["low"] != low or row["focus_losses"] or abs(row["seconds"] - 16) > .2
            or row["driver"] != "metal" or row["vsync"] or row["display"]["internal"] != ("(1892, 792)" if low else "(3440, 1440)")):
        raise ValueError(path)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("build")
    parser.add_argument("tag")
    parser.add_argument("cases", nargs="*")
    parser.add_argument("--trace", action="store_true")
    args = parser.parse_args()
    guard(parser, 3_800_000_000 if args.tag == "build" else 6_000_000_000 if args.trace else 60_000_000,
          args.build, args.tag)
    if args.tag == "build":
        probe.build(D / args.build / "pack", instrument, disposable=True)
    else:
        failed = []
        for spec in args.cases:
            q, case, n, key = spec.split("/")
            try:
                trial(args.build, args.tag, q, case, int(n), int(key), args.trace)
            except Exception as error:
                print("FAILED", spec, repr(error), flush=True)
                failed.append(spec)
        if failed:
            raise SystemExit(str(failed))
