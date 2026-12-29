"""Simultaneous HQ-14 and C++ runs in separate worlds, outside performance windows."""
import json
from pathlib import Path
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]
GODOT = ROOT / ".tools/Godot.app/Contents/MacOS/Godot"


def compare(folder, kind):
    jobs = []
    for mode in ("hq14", "swarm"):
        log = folder / f"{kind}-{mode}.log"
        args = [GODOT, "--headless", "--path", ROOT, "--fixed-fps", "60", "--script",
                "tests/swarm_compare.gd", "--", "--automated", f"--{mode}-battle",
                "--ground-kind", str(kind), "--battle-close"]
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
            or any(t["kind"] != kind or t["kills"] > 1 or len(t["rows"]) != 6 for t in pair)
            or any(abs(old["initial"][k] - new["initial"][k]) > .05 for k in ("x", "z", "hp"))):
        raise RuntimeError(pair)
    if set(old["seen"]) != set(new["seen"]):
        raise RuntimeError(f"Different states in {folder}, {kind}: {old['seen']} / {new['seen']}")
    if kind == 7 and new["events"].get("quill", 0) != 3:
        raise RuntimeError(f"Unexpected burst in {folder}")
    print(kind, old["seen"], new["seen"], new["events"], flush=True)
    (folder / f"{kind}.json").write_text(json.dumps(pair, indent=2))


if __name__ == "__main__":
    folder = ROOT / ".tools/tmp/swarm3" / time.strftime("pairs-%Y%m%d-%H%M%S")
    folder.mkdir(parents=True)
    print(folder, flush=True)
    for k in (7, 6, 2, 8, 3, 12, 9, 10, 0):
        compare(folder, k)
