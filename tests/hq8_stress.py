"""One serial, resource-bounded HQ8 sweep. Run after normal acceptance."""
import argparse
import fcntl
import json
import math
import os
from pathlib import Path
import subprocess
import time

ROOT = next(p for p in Path(__file__).resolve().parents if (p / "project.godot").is_file())
BASE = ROOT / ".tools/tmp/hq8-stress"
SIZES = (2500, 5000, 10000)


def rss_mib(pid):
    value = subprocess.run(["ps", "-o", "rss=", "-p", str(pid)], text=True,
                           stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=1)
    if value.returncode or not value.stdout.strip().isdigit():
        raise RuntimeError("RSS unavailable")
    return int(value.stdout) / 1024


def stop(child):
    if child.poll() is None:
        child.terminate()
        try:
            child.wait(timeout=2)
        except subprocess.TimeoutExpired:
            child.kill()
            child.wait(timeout=3)


def assess(row, data):
    if (data["mode"], data["requested"], data["trial"]) != (row["mode"], row["count"], row["trial"]):
        return "unexpected sample"
    if data["errors"]:
        return str(data["errors"])
    if data["native"]["queries"] <= 0:
        return "no native calls"
    if row["mode"] == "cpu":
        times = sorted(x["pass_us"] / 1000 for x in data["passes"])
        row.update(pass_median_ms=(times[len(times)//2] + times[(len(times)-1)//2]) / 2,
                   pass_max_ms=max(times))
        if row["pass_max_ms"] >= 1000:
            return "CPU pass >= 1 s"
    else:
        w = data["battle"]["window"]
        row.update(released=data["released"], peak_live=data["peak_live"], start=data["start"],
                   finish=data["finish"], ratio=w["sim_s"] / w["seconds"])
        for field in ("fps", "low_1pct", "p95_ms", "p99_ms", "max_ms", "shots", "ticks",
                      "frames", "sim_s", "seconds", "peak_event_live", "tick_error"):
            row[field] = w[field]
        if row["peak_live"] != row["count"] or not w["complete"] or not w["focused"] or not w["shots"]:
            return "incomplete combat"
        if row["max_ms"] >= 2000 or row["ratio"] < .1 or row["fps"] < 1:
            return "unresponsive battle"
    return ""


def attempt(cfg, folder, count, trial):
    base = folder / f"{count}-{'trial' if trial else 'measure'}"
    out = base.with_suffix(".json")
    log = base.with_suffix(".log")
    cmd = [cfg.godot, "--path", str(ROOT), "--log-file", str(base.with_suffix(".engine.log")),
           "--headless" if cfg.mode == "cpu" else "--disable-vsync",
           "--script", "res://tests/hq8_stress.gd", "--", "--automated", "--guarded",
           "--test", cfg.mode, "--count", str(count), "--out", str(out)]
    if trial:
        cmd.append("--trial")
    row = dict(count=count, trial=trial, mode=cfg.mode, peak_rss_mib=0, stop="", command=cmd)
    deadline = min(cfg.timeout, 60 if trial else cfg.timeout)
    start = time.monotonic()
    with log.open("x") as stream:
        child = subprocess.Popen(cmd, cwd=ROOT, stdout=stream, stderr=subprocess.STDOUT)
        try:
            previous = start
            while child.poll() is None:
                now = time.monotonic()
                if now - start >= deadline:
                    row["stop"] = "timeout"
                    break
                if now - previous >= 3:
                    row["stop"] = "monitor lag"
                    break
                previous = now
                try:
                    rss = rss_mib(child.pid)
                except (RuntimeError, OSError, subprocess.TimeoutExpired):
                    if child.poll() is None:
                        row["stop"] = "RSS monitor failed"
                    break
                row["peak_rss_mib"] = max(row["peak_rss_mib"], rss)
                if rss >= cfg.rss_mib:
                    row["stop"] = "RSS limit"
                    break
                try:
                    child.wait(timeout=.1)
                except subprocess.TimeoutExpired:
                    pass
        finally:
            stop(child)
        row.update(exit=child.returncode, elapsed_s=time.monotonic()-start)
    text = log.read_text(errors="replace")
    row["objectdb"] = "ObjectDB" in text and "leaked at exit" in text
    if row["stop"]:
        return row
    if row["exit"] or "ERROR:" in text or row["objectdb"] or not row["peak_rss_mib"]:
        row["stop"] = "engine error, ObjectDB leak warning or no RSS"
        return row
    try:
        row["stop"] = assess(row, json.loads(out.read_text()))
    except (OSError, ValueError, KeyError, TypeError, ArithmeticError, IndexError) as err:
        row["stop"] = f"missing or invalid measurement: {err}"
    return row


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("cpu", "battle"))
    parser.add_argument("--godot", default=str(ROOT / ".tools/Godot.app/Contents/MacOS/Godot"))
    parser.add_argument("--through", type=int, choices=SIZES, default=2500)
    parser.add_argument("--timeout", type=float, default=120)
    parser.add_argument("--rss-mib", type=float, default=6144)
    cfg = parser.parse_args()
    if any(not math.isfinite(x) or x <= 0 for x in (cfg.timeout, cfg.rss_mib)):
        parser.error("limits must be positive and finite")
    if not (ROOT / "tests/hq8_stress.gd").is_file():
        parser.error("integrate tests/hq8_stress.gd and the native module first")
    BASE.mkdir(parents=True, exist_ok=True)
    with (BASE / "sweep.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        folder = BASE / (time.strftime("%Y%m%d-%H%M%S") + f"-{cfg.mode}-{os.getpid()}")
        folder.mkdir()
        print(folder, flush=True)
        summary = dict(settings=vars(cfg), runs=[], passed=[], untested=list(SIZES),
                       limits={"trial_timeout_s":min(60, cfg.timeout), "min_battle_fps":1,
                               "min_clock_ratio":.1, "max_frame_ms":2000, "max_pass_ms":1000})
        for n in SIZES:
            if n > cfg.through:
                break
            summary["untested"].remove(n)
            for trial in (True, False):
                if cfg.mode == "battle":
                    time.sleep(2)
                row = attempt(cfg, folder, n, trial)
                summary["runs"].append(row)
                if not row["stop"] and not trial:
                    summary["passed"].append(n)
                (folder / "summary.json").write_text(json.dumps(summary, indent=2))
                print(n, "trial" if trial else "measure", row["stop"] or "ok",
                      round(row["peak_rss_mib"]), "MiB", flush=True)
                if row["stop"]:
                    return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
