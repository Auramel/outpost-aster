"""Build and run an isolated macOS release harness. Never edits the shipping pack."""
import argparse
import fcntl
import json
import os
from pathlib import Path
import re
import subprocess
import time
import threading

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / ".tools/tmp/hq8"
ENGINE = os.environ.get("GODOT", str(ROOT / ".tools/Godot.app/Contents/MacOS/Godot"))
CASES = ("ordinary", "h500", "mixed", "heavy")


def build(folder, instrument=None):
    project = folder / "probe"
    project.mkdir(parents=True, exist_ok=False)
    for name in ("default_bus_layout.tres", "project.godot", "export_presets.cfg", "assets",
                 "scripts", "scenes", ".godot", "native"):
        source = ROOT / name
        if source.exists():
            subprocess.run(["cp", "-cR", source, project], check=True)
    config = project / "project.godot"
    config.write_text(config.read_text().replace("res://scenes/loading.tscn", "res://drive.tscn"))
    (project / "perimeter_fixture.gd").write_bytes((ROOT / "tests/perimeter_fixture.gd").read_bytes())
    # Release templates don't run an external --script. Host the same two
    # SceneTree probes in a temporary main scene, forwarding their tree calls.
    (project / "probe_progress.gd").write_bytes((ROOT / "tests/probe_progress.gd").read_bytes())
    for name in ("siege_timing.gd", "horde_field.gd"):
        text = (ROOT / "tests" / name).read_text()
        text = text.replace("extends SceneTree", "extends Node").replace("func _initialize()", "func _ready()")
        text = re.sub(r"(?<![.\w])(root|paused|physics_frame|process_frame|current_scene|node_added|quit)\b",
                      r"get_tree().\1", text)
        text = text.replace("res://tests/", "res://")
        text = text.replace('ProjectSettings.globalize_path("res://.tools/tmp/")',
                            "OS.get_executable_path()" + ".get_base_dir()" * 5)
        (project / name).write_text(text)
    (project / "drive.gd").write_text('''extends Node
func _ready() -> void:
	print("ASTER BENCH release=", OS.has_feature("release"), " native=", ClassDB.class_exists("AsterGroundSpacing"))
	var driver: Node = preload("res://horde_field.gd").new() if "--native" in OS.get_cmdline_user_args() else preload("res://siege_timing.gd").new()
	add_child(driver)
''')
    (project / "drive.tscn").write_text('''[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://drive.gd" id="1"]

[node name="Benchmark" type="Node"]
script = ExtResource("1")
''')
    if instrument is not None:
        instrument(project)
    app = folder / "Measure.app"
    for stage, args in [("import", ["--editor", "--import"]), ("export", ["--export-release", "macOS", app])]:
        path = folder / (stage + ".log")
        with path.open("w") as log:
            subprocess.run([ENGINE, "--headless", "--path", project, *args], stdout=log,
                           stderr=subprocess.STDOUT, check=True)
        if "ERROR:" in path.read_text():
            raise RuntimeError(path)
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)


def clock_edges(path, stop, edges, start_trace=None):
    # Independent of the physics engine. Only two writes from the game.
    while not stop.wait(.01):
        if path.exists():
            edge = path.read_text()
            if edge in ("start", "end"):
                first = edge not in edges
                edges.setdefault(edge, time.monotonic_ns())
                if edge == "start" and first and start_trace:
                    start_trace()
                if edge == "end":
                    return


def run(folder, case, label, field_seconds=16, *, field_seed=71, extra_args=(), trace=False):
    exe, = (folder / "Measure.app/Contents/MacOS").iterdir()
    base = OUT / (label + "-" + case)
    args = ["--clear", "--swarm", "--ground-limit", "125", "--contact", "150", "--seed", "723"]
    if case == "h500":
        args += ["--approach", "141", "--isolated", "--horde", "500"]
    if case in ("mixed", "heavy"):
        storm = case == "heavy"
        args = ["--clock-edges", "--native", "--mode", "storm" if storm else "mixed", "--defense", "heavy" if storm else "full",
                "--seconds", str(field_seconds), "--native-offset", "-9", "--sample", "2", "--key", str(field_seed),
                "--out", str(base) + "-field.json"]
        if storm:
            args.append("--breach")
    path = base.with_suffix(".log")
    samples = []
    marker = folder / "progress.txt"
    previous = marker.read_text() if marker.exists() else ""
    moved = 0.0
    with path.open("x") as log:
        start = time.monotonic()
        command = [exe, "--log-file", str(base) + ".engine", "--disable-vsync",
                   "--", "--automated", "--probe-watch", "--spacing-proof", *args, *extra_args]
        proc = subprocess.Popen(command, stdout=log, stderr=subprocess.STDOUT)
        stop = threading.Event()
        edges = {}
        watcher = None
        recorder = []
        folder_gpu = base.with_name(base.name + "-metal")

        def start_trace():
            folder_gpu.mkdir()
            recorder.append(subprocess.Popen(["xcrun", "xctrace", "record", "--no-prompt",
                                               "--template", "Metal System Trace", "--output",
                                               folder_gpu / "gpu.trace", "--time-limit", "10s",
                                               "--attach", str(proc.pid)]))

        if "--clock-edges" in args:
            marker_file = Path(str(base) + "-field.json.edge")
            watcher = threading.Thread(target=clock_edges, args=(marker_file, stop, edges, start_trace if trace else None), daemon=True)
            watcher.start()
        try:
            while proc.poll() is None:
                elapsed = time.monotonic() - start
                if marker.exists():
                    current = marker.read_text()
                    if current and current != previous:
                        previous = current
                        moved = elapsed
                if elapsed > 1300 or elapsed - moved > 165:
                    raise TimeoutError(case)
                rss = subprocess.run(["ps", "-o", "rss=", "-p", str(proc.pid)],
                                     capture_output=True, text=True).stdout.strip()
                if rss.isdigit():
                    samples.append([elapsed, int(rss) / 1024])
                try:
                    proc.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    continue
        finally:
            stop.set()
            if watcher:
                watcher.join()
            if proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait()
    data = {"status": proc.returncode, "duration": time.monotonic() - start, "rss_mib": samples}
    if trace:
        from swarm_march import metal_time
        if not recorder:
            raise RuntimeError("Missing Metal capture for " + str(base))
        try:
            if recorder[0].wait(timeout=120):
                raise RuntimeError("Failed Metal capture for " + str(base))
        finally:
            if recorder[0].poll() is None:
                recorder[0].terminate()
                recorder[0].wait(timeout=10)
        data["metal"] = metal_time(folder_gpu, proc.pid)
    if "start" in edges and "end" in edges:
        data["external_seconds"] = (edges["end"] - edges["start"]) / 1e9
    base.with_suffix(".json").write_text(json.dumps(data))
    text = path.read_text()
    if "ASTER BENCH release=true" not in text or "SCRIPT ERROR:" in text:
        raise RuntimeError(path)
    if "native=true" in text and "ASTER NATIVE SPACING" not in text:
        raise RuntimeError("No native calls in " + str(path))
    if case in ("mixed", "heavy"):
        field = json.loads(Path(str(base) + "-field.json").read_text())
        if field["errors"] or not field["native"]["window"]["complete"]:
            raise RuntimeError("Incomplete field window " + str(path))
    elif "SIEGE TIMING approach" not in text:
        raise RuntimeError("Incomplete siege window " + str(path))
    print(path, proc.returncode, flush=True)
    return proc.returncode


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("tag")
    parser.add_argument("--build", action="store_true")
    parser.add_argument("--cases", choices=CASES, nargs="+")
    parser.add_argument("--label")
    parser.add_argument("--field-seconds", type=int, choices=range(1, 49), default=16, metavar="1..48")
    opts = parser.parse_args()
    label = opts.label or "r" + opts.tag
    if not all(re.fullmatch(r"[a-zA-Z0-9_-]+", v) for v in [opts.tag, label]):
        parser.error("Use a simple alphanumeric tag and label")
    tmp = OUT / "tmp"
    tmp.mkdir(parents=True, exist_ok=True)
    os.environ["TMPDIR"] = str(tmp)
    directory = OUT / opts.tag
    with (tmp / "outpost-aster-probe.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if opts.build:
            build(directory)
        status = [run(directory, case, label, opts.field_seconds) for case in opts.cases or ()]
        raise SystemExit(int(any(status)))
