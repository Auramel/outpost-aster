#!/usr/bin/env python3
"""One release-pack measurement per command. Summarize independent windows, never pooled frames."""
import argparse
import csv
import fcntl
import gzip
import hashlib
import json
import math
import re
import statistics as stats
import struct
import subprocess
import sys
import tempfile
import time
from pathlib import Path

SIZE = "(3440, 1440)"
NATIVE = dict(aa=6, upscale=0, internal=SIZE, viewport=SIZE)
ALL = [13, 4, 7, 4]
START = {"legacy": [2, 0, 1, 0], "default": [6, 0, 1, 0], "garrison": ALL}
ROOT = Path(__file__).resolve().parents[1]
ENGINE = ROOT/"dist/Outpost Aster.app/Contents/MacOS/Форпост Астер"

# No --script, --path or --main-pack in the release template. Start a tiny
# scene that attaches the same unmodified measurement script to its SceneTree.
BOOT = b'''extends Node

func _ready() -> void:
    if OS.is_debug_build() or not OS.has_feature("release") or not OS.has_feature("template"):
        printerr("FAIL expected a release template")
        get_tree().quit(1)
        return
    print("ASTER RELEASE ", Engine.get_version_info().string, " ", Engine.get_architecture_name())
    var tree := get_tree()
    tree.set_script(preload("res://swarm_probe.gd"))
    tree.call_deferred("_initialize")
'''
SCENE = b'''[gd_scene load_steps=2 format=3]
[ext_resource type="Script" path="res://swarm_boot.gd" id="1"]
[node name="SwarmBench" type="Node"]
script = ExtResource("1")
'''
CHECK = b'''extends SceneTree
const GAME := preload("res://scenes/outpost.tscn")
func _initialize() -> void:
    print("ASTER CHECK ", GAME.resource_path, " ", AsterBug.Kind.size())
    quit()
'''


def release_pack(copy, probe):
    """Redirect the launch scene on a private APFS clone of a Godot 4.7 PCK v4.

    All original assets remain at their original offsets. Reuse unchanged
    directory entries verbatim. Reject other formats, encrypted or nested packs.
    """
    with copy.open("r+b") as pck:
        magic, version, major, minor, _, flags, base, index = struct.unpack("<4s5I2Q", pck.read(40))
        require((magic, version, major, minor, flags, base) == (b"GDPC", 4, 4, 7, 2, 112),
                "expected an unencrypted Godot 4.7 standalone release pack")
        pck.seek(index)
        count, = struct.unpack("<I", pck.read(4))
        entries = {}
        for _ in range(count):
            length, = struct.unpack("<I", pck.read(4))
            label = pck.read(length)
            path = label.rstrip(b"\x00")
            fields = pck.read(36)
            require(path not in entries and len(fields) == 36, "bad directory entry")
            entries[path] = struct.pack("<I", length) + label + fields
        require(not pck.read(1), "unexpected trailer")
        offset, size, checksum, flags = struct.unpack("<QQ16sI", entries[b"project.binary"][-36:])
        pck.seek(base+offset)
        config = pck.read(size)
        original = b"res://scenes/loading.tscn"
        target = b"res://swarm_entry___.tscn"
        require(not flags and hashlib.md5(config).digest() == checksum and config.startswith(b"ECFG")
                and len(target) == len(original) and config.count(original) == 1, "unexpected project entry")
        extras = {target[6:]: SCENE, b"swarm_boot.gd": BOOT, b"swarm_probe.gd": probe}
        require(not entries.keys() & extras.keys(), "benchmark name collision")
        extras[b"project.binary"] = config.replace(original, target)
        pck.seek(index)
        for path, data in extras.items():
            label = path + b"\x00" * (-len(path) % 4)
            entries[path] = struct.pack("<I", len(label)) + label + struct.pack(
                "<QQ16sI", pck.tell()-base, len(data), hashlib.md5(data).digest(), 0)
            pck.write(data)
            pck.write(b"\x00" * (-pck.tell() % 16))
        directory = pck.tell()
        pck.write(struct.pack("<I", len(entries)))
        for path in sorted(entries):
            pck.write(entries[path])
        pck.truncate()
        pck.seek(32)
        pck.write(struct.pack("<Q", directory))


def release_run(pack, out=None, script=None, args=None):
    """One template process, same serialization and RSS sampling as run_probe.py."""
    tmp = out.parent if out else ROOT/".tools/tmp"
    tmp.mkdir(exist_ok=True, parents=True)
    with open(Path(tempfile.gettempdir())/"outpost-aster-probe.lock", "a") as lock, \
            tempfile.TemporaryDirectory(dir=tmp, prefix="swarm-measure-") as directory:
        fcntl.flock(lock, fcntl.LOCK_EX)
        exe = Path(directory)/"SwarmBench"
        clone = exe.with_suffix(".pck")
        for src, dst in ((ENGINE, exe), (pack, clone)):
            subprocess.run(["/bin/cp", "-c", str(src), str(dst)], check=True)
            require(not dst.samefile(src), "temporary files must be separate")
        probe = (ROOT/"tests"/script).read_bytes() if script else CHECK
        release_pack(clone, probe)
        if out is None:
            p = subprocess.run([str(exe), "--headless", "--quit-after", "5", "--", "--automated"],
                               cwd=directory, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30)
            print(p.stdout)
            require(not p.returncode and "ASTER RELEASE " in p.stdout and "ASTER CHECK res://scenes/outpost.tscn 12" in p.stdout,
                    "release bootstrap failed")
            return
        # Select a window at startup, before Cocoa begins the project's native fullscreen transition.
        if "--compact" in args:
            (exe.parent / "override.cfg").write_text("[display]\nwindow/size/mode=0\n")
        cmd = [str(exe), "--log-file", str(out.resolve().with_suffix(".engine.log")), "--disable-vsync", "--", *args]
        log = out.with_suffix(".log")
        rss = []
        with log.open("x") as handle:
            begin = time.monotonic()
            proc = subprocess.Popen(cmd, cwd=directory, stdout=handle, stderr=subprocess.STDOUT)
            try:
                while proc.poll() is None:
                    now = time.monotonic()-begin
                    if now > 300:
                        raise TimeoutError(out)
                    value = subprocess.run(["ps", "-o", "rss=", "-p", str(proc.pid)],
                                           capture_output=True, text=True).stdout.strip()
                    if value.isdigit():
                        rss.append([round(now, 3), round(int(value)/1024, 2)])
                    try:
                        proc.wait(timeout=2)
                    except subprocess.TimeoutExpired:
                        continue
            finally:
                if proc.poll() is None:
                    proc.terminate()
                    proc.wait()
        lines = log.read_text().splitlines()
        errors = [s for s in lines if s.startswith(("ERROR:", "SCRIPT ERROR", "FAIL "))]
        if not any(s.startswith("ASTER RELEASE ") for s in lines):
            errors.append("No release template marker")
        runs = [json.loads(s[len("ASTER RESULT "):]) for s in lines if s.startswith("ASTER RESULT ")]
        data = dict(runs=runs, rss_mib=rss, duration=time.monotonic()-begin, status=proc.returncode,
                    command=cmd, errors=errors, engine=str(ENGINE), pack=str(pack), script=script,
                    probe_sha256=hashlib.sha256(probe).hexdigest())
        out.with_suffix(".json").write_text(json.dumps(data, ensure_ascii=False, indent=1)+"\n")


def expected_units(ground):
    # Independent reference, in Kind order. The last ground slot is always the supertank.
    lane = [0, 7, 0, 6, 0, 7, 0, 2, 0, 7, 0, 3]
    units = [lane[i % 12] for i in range(ground - 1)] + [8] + [1, 1, 4, 1, 5] * 8
    counts = [units.count(k) for k in range(12)]
    if ground == 80 and counts != [40, 24, 6, 6, 8, 8, 7, 20, 1, 0, 0, 0]:
        raise ValueError("80+40 reference changed")
    return counts


def flags(meta):
    if meta["approach"] is not None:
        params = ["--ground-limit", str(meta["ground"]), "--approach", str(meta["approach"])]
        if meta["start"] != "default":
            params.append("--legacy-start" if meta["start"] == "legacy" else "--garrison")
        script = "siege_timing.gd"
    else:
        from profile_r5 import cases
        script = "render_probe.gd"
        params = cases["fixed"] + ["--placement", "--stress-count", str(meta["ground"])]
    return script, ["--automated", *params, "--swarm", "--seed", str(meta["seed"])]


def require(ok, message):
    if not ok:
        raise ValueError(message)


def check_setup(setup, meta):
    for k, expected in dict(cap=[meta["ground"], 40], arch="arm64", quality=2, driver="metal",
                            renderer="forward_plus", hz=60, time_scale=1,
                            mounts=START[meta["start"]], t5=2 if meta["start"] == "garrison" else 0).items():
        require(setup[k] == expected, f"{k}={setup[k]} expected {expected}")
    require("M4" in setup["gpu"], setup["gpu"])
    require(setup["audio"].lower() in ("coreaudio", "core audio"), setup["audio"])


def read_run(path, meta):
    data = json.loads(path.with_suffix(".json").read_text())
    require(not data["errors"] and data["status"] == 0, f"process {data['status']} {data['errors'][:2]}")
    command = data["command"]
    script, args = flags(meta)
    if meta.get("release"):
        require(data["probe_sha256"] == hashlib.sha256((ROOT/"tests"/script).read_bytes()).hexdigest(),
                "probe changed since recording")
        require(command[1:] == ["--disable-vsync", "--", *args] and data["pack"] == meta["pack"]
                and data["engine"] == str(ENGINE) and data["script"] == script, "wrong release setup")
    else:
        require(command[1:] == ["--path", str(ROOT), "--disable-vsync", "--main-pack", meta["pack"],
                                "--script", str(ROOT/"tests"/script), "--", *args], "unexpected flags or pack")
    natural = meta["approach"] is not None
    if natural:
        timing = {}
        for line in path.with_suffix(".log").read_text().splitlines():
            if line.startswith(("SIEGE TIMING ", "SIEGE FRAMES ")):
                _, kind, name, payload = line.split(" ", 3)
                timing[kind, name] = json.loads(payload)
        setup = timing["TIMING", "setup"]
        record = timing["TIMING", "approach"]
        rows = timing["FRAMES", "approach"]
        require(not record["failed"] and record["max_band"] > 0, "no approach or simulation failed")
        require(abs(timing["TIMING", "gap"]["tick_error"]) < .01, "gap tick drift")
        require(abs(record["start"]-meta["approach"]) < .2, "wrong window")
        require(setup["size"] in (SIZE, "(3440.0, 1440.0)") and setup["scale"] == 1
                and setup["buffers"] == record["buffers"] == NATIVE, "buffers")
        require(all(0 <= r[3] <= meta["ground"] and 0 <= r[4] <= 40 for r in rows), "quota exceeded")
        ms = [r[1]/1000 for r in rows]
        ticks = [r[2] for r in rows]
        require(abs((record["end"]-record["start"])*60-sum(ticks)) < .1, "physics tick count")
        display, mode, screen, seed, vsync, limit = (setup[k] for k in ("window", "mode", "screen", "seed", "vsync", "max_fps"))
    else:
        record, = data["runs"]
        setup = record["fixture"]
        require(setup["units"] == expected_units(meta["ground"]) and setup["ground"] == meta["ground"]
                and setup["air"] == 40, f"starting roster {setup}")
        require(setup["drones"] == 8 and setup["engineers"] == 5, "incomplete fleet")
        require(record["warmup"] == .1 and record["args"] == args, "peak protocol")
        require(not record["lost"] and record["gpu_buffers"] == NATIVE, "lost or non-native buffers")
        ms, ticks = record["frame_ms"], record["tick_counts"]
        require(sum(ticks) == record["ticks"], "physics tick count")
        display, mode, screen, seed, vsync, limit = (record[k] for k in ("display", "window_mode", "screen", "seed", "vsync", "max_fps"))
    check_setup(setup, meta)
    require(record["focused"], "focus lost")
    require(display == screen == SIZE and mode in (3, 4) and vsync == limit == 0 and seed == meta["seed"], "display, cap or seed")
    mounts = record["per_mount"]
    require(len(mounts) == sum(setup["mounts"]) + setup["t5"], "mount count")
    require(min(mounts.values()) >= 0 and sum(mounts.values()) > 0, "no firing or counter reset")
    if not natural:
        require(min(mounts.values()) > 0 and sum(record["shots"]) == sum(mounts.values()), f"not all 30 firing {mounts}")
    n = len(ms)
    sec = record["seconds"]
    require(n == record["frames"] == len(ticks) and abs(sum(ms)-1000*sec) < .1, "frame accounting")
    require(15.8 <= sec and (natural or sec-ms[-1]/1000 <= 16.001), "window length")
    require(abs(sec-16) < .25 if natural else sec >= 16, "window duration")
    ordered = sorted(ms)
    samples = record["samples"]
    require(len(samples) >= 15, "missing samples")
    ground, air = [], []
    for sample in samples:
        units = sample["units"]
        require(len(units) == 12 and sum(units) == sample["active"], "invalid sampled population")
        air.append(units[1] + units[4] + units[5] + units[11])
        ground.append(sum(units)-air[-1])
        require(ground[-1] <= meta["ground"] and air[-1] <= 40, "sample exceeds quota")
    if not natural:
        require(all(max(s[k] for s in samples) > 0 for k in ("drones", "engineers")), "no logistics")
        # Kamikazes detonate even at 100k HP. Let the director refill them and
        # retain every snapshot instead of silently turning off that gameplay.
        require(samples[0]["units"] == setup["units"], "roster changed before window")
        require(min(ground) == meta["ground"], "ground pressure fell below the fixture")
        # A fixed observer. Reject even an accidental shot, movement or view change.
        for s in samples:
            eye = [float(v) for v in s["eye"].strip("()").split(",")]
            require(math.dist(eye, (-14.59697, 3.97866, 17.30684)) < .001
                    and abs(math.remainder(s["yaw"] - math.pi - .25, math.tau)) < 1e-4
                    and abs(s["pitch"]+.19) < 1e-4 and s["kick"] == 0 and s["fov"] == 79, "observer moved or fired")
    summary = dict(fps=n/sec, low=1000/stats.mean(ordered[-math.ceil(.01*n):]),
                   p95=ordered[math.ceil(.95*n)-1], p99=ordered[math.ceil(.99*n)-1],
                   maximum=ordered[-1], over50=sum(m>50 for m in ms), over100=sum(m>100 for m in ms),
                   rss_mib=max(r[1] for r in data["rss_mib"]), renderer_mib=max(s["renderer_mib"] for s in samples),
                   avg_ground=stats.mean(ground), avg_air=stats.mean(air), min_ground=min(ground), min_air=min(air),
                   shots=sum(mounts.values()), firing=sum(v > 0 for v in mounts.values()),
                   max_band=record.get("max_band", 0), max_group=record.get("max_group", 0),
                   frames=n, ticks=sum(ticks), seconds=sec)
    for k in ("active", "near", "drones", "engineers", "storm"):
        summary[k] = stats.mean(s[k] for s in samples)
    return summary, setup, samples, mounts, zip(ms, ticks)


def inspect(path):
    meta = json.loads(path.read_text())
    row = dict(run=path.stem, variant=meta["variant"], ground=meta["ground"], seed=meta["seed"],
               engine="release" if meta.get("release") else "standard",
               start=meta["start"], approach=meta["approach"], valid=False, reason="")
    try:
        metrics, setup, samples, mounts, frames = read_run(path, meta)
    except (OSError, KeyError, ValueError, IndexError, TypeError, ZeroDivisionError) as err:
        row["reason"] = str(err)
        print(path.stem, "EXCLUDED", err)
        return row, {}, [], {}, [], {}
    row.update(valid=True, version=setup["version"], gpu=setup["gpu"], audio=setup["audio"],
               units=setup.get("units", []), **metrics)
    print(path.stem, " ".join(f"{key}={value:.2f}" for key, value in metrics.items()))
    return row, metrics, samples, mounts, frames, setup


def run(options):
    name = options.name
    require(re.fullmatch(r"[a-zA-Z0-9_-]+", name), "use a unique alphanumeric run ID")
    require(options.pack.is_file(), "missing release pack")
    require(options.approach is None or options.approach >= 13, "allow 8 s release and 4 s recovery")
    require(options.approach is not None or not options.legacy_start, "peak requires full garrison")
    start = "legacy" if options.legacy_start else "garrison" if options.garrison or options.approach is None else "default"
    meta = dict(variant=options.variant or name[0], ground=options.ground, seed=options.seed,
                pack=str(options.pack.resolve()), approach=options.approach, start=start, release=options.release)
    options.work.mkdir(exist_ok=True, parents=True)
    out = options.work.resolve()/name
    path = out.with_suffix(".run")
    require(not any(out.with_suffix(ext).exists() for ext in (".log", ".json", ".run")), "use a new run ID")
    script, args = flags(meta)
    with path.open("x") as handle:
        json.dump(meta, handle)
    if options.release:
        release_run(Path(meta["pack"]), out, script, args)
    else:
        subprocess.run([sys.executable, "-B", str(ROOT/"tests/run_probe.py"), str(out), "--pack", meta["pack"],
                        "--script", script, "--", *args[1:]], cwd=ROOT, check=True)
    return int(not inspect(path)[0]["valid"])


def write_rows(path, rows):
    with path.open("w", newline="") as output:
        writer = csv.DictWriter(output, fieldnames=list(dict.fromkeys(k for row in rows for k in row)), lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def aggregate(options):
    dest = options.dest
    dest.mkdir(exist_ok=True, parents=True)
    (dest/".gdignore").touch()
    groups, runs, samples, mounts, summaries = {}, [], [], [], []
    keys = ("variant", "ground", "start", "approach", "seed", "engine", "version", "gpu", "audio")
    with gzip.open(dest/"frames.csv.gz", "wt", newline="") as handle:
        out = csv.writer(handle, lineterminator="\n")
        out.writerow(["run", "frame", "ms", "ticks"])
        for path in sorted(options.work.glob("*.run"), key=lambda p:p.stat().st_mtime_ns):
            row, metrics, states, counts, frames, _ = inspect(path)
            runs.append(row)
            if not row["valid"]:
                continue
            groups.setdefault(tuple(row[k] for k in keys), []).append(metrics)
            samples.extend(dict(run=path.stem, **s) for s in states)
            mounts.append(dict(run=path.stem, **counts))
            out.writerows([path.stem, i, ms, tick] for i, (ms, tick) in enumerate(frames))
    for group, records in groups.items():
        item = dict(zip(keys, group), runs=len(records))
        for key in records[0]:
            series = [r[key] for r in records]
            item[key] = stats.median(series)
            item[key+"_min"], item[key+"_max"] = min(series), max(series)
        summaries.append(item)
    for name, rows in (("runs", runs), ("samples", samples), ("mounts", mounts), ("summary", summaries)):
        write_rows(dest/(name+".csv"), rows)
    return int(not groups)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    subs = parser.add_subparsers(dest="action", required=True)
    one = subs.add_parser("run")
    one.add_argument("work", type=Path)
    one.add_argument("name")
    one.add_argument("--variant")
    one.add_argument("--pack", type=Path, required=True)
    one.add_argument("--release", action="store_true", help="use the macOS export template from dist")
    one.add_argument("--ground", type=int, required=True, choices=[80, 95, 110, 125, 140])
    one.add_argument("--approach", type=float)
    one.add_argument("--seed", type=int, default=723)
    start = one.add_mutually_exclusive_group()
    start.add_argument("--legacy-start", action="store_true")
    start.add_argument("--garrison", action="store_true")
    summary = subs.add_parser("summary")
    summary.add_argument("work", type=Path)
    summary.add_argument("dest", type=Path)
    check = subs.add_parser("check", help="headless check of release entry only, no timing")
    check.add_argument("--pack", type=Path, required=True)
    options = parser.parse_args()
    if options.action == "check":
        return release_run(options.pack.resolve())
    return run(options) if options.action == "run" else aggregate(options)


if __name__ == "__main__":
    sys.exit(main())
