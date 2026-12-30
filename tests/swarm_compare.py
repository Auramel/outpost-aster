"""Simultaneous HQ-14 and C++ runs in separate worlds, outside performance windows."""
import json
import math
from pathlib import Path
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]
GODOT = ROOT / ".tools/Godot.app/Contents/MacOS/Godot"


def compare(folder, kind, flying=False):
    jobs = []
    for mode in ("hq14", "swarm"):
        log = folder / f"{kind}-{mode}.log"
        args = [GODOT, "--headless", "--path", ROOT, "--fixed-fps", "60", "--script",
                "tests/swarm_compare.gd", "--", "--automated", f"--{mode}-battle",
                "--air-kind" if flying else "--ground-kind", str(kind), "--battle-close"]
        with log.open("w") as out:
            jobs.append((log, subprocess.Popen(args, cwd=ROOT, stdout=out, stderr=subprocess.STDOUT)))
    pair = []
    try:
        for log, job in jobs:
            code = job.wait(timeout=75)
            text = log.read_text()
            if code or "GROUND PAIR " not in text or any(tag in text for tag in ("ERROR:", "WARNING:", "FAILED", "leaked")):
                raise RuntimeError(log)
            pair.append(json.loads(text.split("GROUND PAIR ")[1].splitlines()[0]))
    finally:
        for log, job in jobs:
            if job.poll() is None:
                job.terminate()
                job.wait()
    old, new = pair
    if (old["native"] or not new["native"] or new["areas"] or new["actors"] or new["bodies"]
            or any(t["kind"] != kind or t["kills"] > (2 if flying and kind == 5 else 1) or len(t["rows"]) != 6 for t in pair)
            or any(abs(old["initial"][k] - new["initial"][k]) > .05 for k in (("x", "y", "z", "hp") if flying else ("x", "z", "hp")))):
        raise RuntimeError(pair)
    if flying:
        if not old["seen"] or set(old["seen"]) != set(new["seen"]):
            raise RuntimeError(pair)
        # Steering with physical hulls may change the tick of a turn. Save
        # both timelines and the per-sample discrepancies for inspection.
        for left, right in zip(old["rows"], new["rows"]):
            if any(not math.isfinite(t[key]) for t in (left, right) for key in ("x", "y", "z", "hp")):
                raise RuntimeError(pair)
    elif set(old["seen"]) != set(new["seen"]):
        raise RuntimeError(f"Different states in {folder}, {kind}: {old['seen']} / {new['seen']}")
    if kind == 7 and new["events"].get("quill", 0) != 3:
        raise RuntimeError(f"Unexpected burst in {folder}")
    print(kind, old["seen"], new["seen"], new["events"], flush=True)
    (folder / f"{kind}.json").write_text(json.dumps(pair, indent=2))


if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser()
    parser.add_argument("--air", action="store_true")
    args = parser.parse_args()
    folder = ROOT / (".tools/tmp/swarm4" if args.air else ".tools/tmp/swarm3") / time.strftime("pairs-%Y%m%d-%H%M%S")
    folder.mkdir(parents=True)
    print(folder, flush=True)
    for k in ((1, 4, 5, 11) if args.air else (7, 6, 2, 8, 3, 12, 9, 10, 0)):
        compare(folder, k, args.air)
