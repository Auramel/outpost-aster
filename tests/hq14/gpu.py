"""Separate Metal diagnostic. Device-wide AGX utilization, not per-process GPU time."""
import fcntl
import json
import plistlib
import statistics
import subprocess
import sys
import threading
import time

from bench import OUT, probe, summary

KEYS = ["Device Utilization %", "Renderer Utilization %", "Tiler Utilization %"]


def utilization():
    xml = subprocess.check_output(["/usr/sbin/ioreg", "-r", "-d", "1", "-c", "AGXAccelerator", "-a"])
    device, = plistlib.loads(xml)
    stats = device["PerformanceStatistics"]
    return [stats[k] for k in KEYS]


def sample(marker, done, rows):
    while not done.wait(.1):
        if marker.exists() and marker.read_text() == "start":
            break
    start = time.monotonic()
    # Exclude first second to avoid sampling the warm-up.
    while not done.wait(1):
        if marker.read_text() != "start":
            break
        values = utilization()
        if marker.read_text() == "start":
            rows.append([round(time.monotonic()-start, 3), *values])


def measure(version, label, case):
    path = OUT / (label + "-" + case)
    marker = path.with_name(path.name + "-field.json.edge")
    if marker.exists():
        raise FileExistsError(marker)
    done = threading.Event()
    rows = []
    worker = threading.Thread(target=sample, args=(marker, done, rows))
    worker.start()
    try:
        if probe.run(OUT / version, case, label, 16, field_seed=71):
            raise RuntimeError(case)
    finally:
        done.set()
        worker.join()
    summary(path)
    if len(rows) < 10:
        raise ValueError("Too few AGX samples")
    stats = {k: [min(col), statistics.median(col), max(col)]
             for k,col in zip(KEYS, list(zip(*rows))[1:], strict=True)}
    path.with_suffix(".gpu").write_text(json.dumps({"keys": KEYS, "samples": rows, "ranges": stats}, indent=2))
    print(path.name, len(rows), stats, flush=True)


if __name__ == "__main__":
    with (OUT / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        utilization()
        for arg in sys.argv[1:]:
            measure(*arg.split(":"))
