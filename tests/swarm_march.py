"""Run matched Release pairs, separate Metal traces or close-up checks on this Mac."""
import argparse
from contextlib import nullcontext
import json
import os
from pathlib import Path
import statistics
import subprocess
import time
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "dist/Outpost Aster.app/Contents/MacOS/Форпост Астер"
FLAGS = {"old": "--hq14-march", "new": "--swarm-march"}


def require(ok, message):
    if not ok:
        raise RuntimeError(message)


def trace_window(folder, enabled):
    if not enabled:
        return nullcontext()
    from oa_trace import Capture
    return Capture(folder)


def run(folder, mode, trace=False, close=False):
    folder.mkdir(parents=True)
    print(folder.name, flush=True)
    args = [APP, "--", "--automated", FLAGS[mode]]
    if close:
        args.extend(["--march-close", "--march-shot"])
    if trace:
        args.append("--march-trace")
    log = folder / "march.log"
    env = dict(os.environ, ASTER_MARCH_DIR=str(folder))
    with trace_window(folder, trace) as capture, log.open("w") as out:
        app = subprocess.Popen(args, env=env, cwd=ROOT, stdout=out, stderr=subprocess.STDOUT)
        try:
            if trace:
                deadline = time.monotonic() + 120
                while not (folder / "begin").exists():
                    require(app.poll() is None and time.monotonic() < deadline, log)
                    time.sleep(.05)
                capture.start(app.pid, "5s")
                capture.wait(100)
            require(app.wait(timeout=180) == 0, log)
        finally:
            if app.poll() is None:
                app.terminate()
                try:
                    app.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    app.kill()
                    app.wait()
        if trace:
            gpu = capture.finish()
    text = log.read_text()
    require("ERROR:" not in text and "MARCH RESULT " in text, log)
    data = json.loads(text.split("MARCH RESULT ")[1].splitlines()[0])
    data["pid"] = app.pid
    if trace:
        data["metal"] = gpu
    require(data["mode"] == mode and data["release"] and data["steps"] == 960 and data["warm"] == 60, log)
    require(data["bodies"] == (0 if mode == "new" else 1000) and data["close"] == close, log)
    require(not data["headless"] and data["driver"] == "metal" and data["vsync"] == 0, log)
    require(data["display"]["viewport"] == "(3440, 1440)" and not data["focus_losses"], log)
    require([s["step"] for s in data["samples"]] == [0, 240, 480, 720, 960], log)
    require(all(s["count"] == 1000 for s in data["samples"]) and data["samples"][-1]["min_m"] > 0, log)
    require(data["low"] == data["cpu"].startswith("Apple M1"), log)
    require(data["display"]["internal"] == ("(1892, 792)" if data["low"] else "(3440, 1440)"), log)
    require(data["display"]["aa"] == (0 if data["low"] else 6), log)
    if close:
        require((folder / ("march-" + mode + "-close.png")).is_file(), log)
    (folder / "result.json").write_text(json.dumps(data, indent=2))
    if not trace:
        print("%.2f мс/шаг, %.2f FPS, %.3f с" % (data["cpu_ms"], data["fps"], data["seconds"]), flush=True)
    return data


def metal_time(folder, pid):
    # Metal can overlap tiling, rendering and compute. Count each instant
    # once per application frame and discard the two partial edge frames.
    xml = folder / "gpu.xml"
    with xml.open("wb") as out:
        subprocess.run(["xcrun", "xctrace", "export", "--input", folder / "gpu.trace", "--xpath",
                        '/trace-toc/run[@number="1"]/data/table[@schema="metal-gpu-intervals"]'],
                       stdout=out, check=True, timeout=90)
    doc = ET.parse(xml)
    refs = {v.get("id"): v for v in doc.iter() if v.get("id")}
    spans = {}
    unassigned = 0
    for row in doc.iter("row"):
        fields = [refs[v.get("ref")] if v.get("ref") else v for v in row]
        if fields[10].findtext("pid") != str(pid) or fields[7].text != "Active" or fields[5].text != "0":
            continue
        # Metal can report a compute interval without an application frame.
        if fields[3].tag == "sentinel":
            unassigned += int(fields[1].text)
            continue
        start = int(fields[0].text)
        spans.setdefault(int(fields[3].text), []).append((start, start + int(fields[1].text)))
    samples = []
    for frame in sorted(spans)[1:-1]:
        last = busy = 0
        for start, end in sorted(spans[frame]):
            busy += max(0, end - max(last, start))
            last = max(end, last)
        samples.append(busy / 1e6)
    require(len(samples) >= 5, "not enough complete application GPU frames")
    result = {"frames": len(samples), "gpu_ms": statistics.median(samples), "mean_ms": statistics.mean(samples)}
    if unassigned:
        result["unassigned_ms"] = unassigned / 1e6
    (folder / "metal.json").write_text(json.dumps(dict(result, samples=samples), indent=2))
    return result


def summarize(rows):
    # Report drift separately. A faster simulation is useful only at the
    # same travel speed, with the same population and comparable density.
    result = {}
    for mode in FLAGS:
        result[mode] = {k: statistics.median(row[k] for row in rows if row["mode"] == mode)
                        for k in ["tick_ms", "cpu_ms", "fps", "low_fps", "seconds"]}
    result["cpu_gain"] = result["old"]["cpu_ms"] / result["new"]["cpu_ms"]
    result["cpu"] = rows[0]["cpu"]
    result["display"] = rows[0]["display"]
    result["clock_ok"] = all(abs(row["seconds"] - 16.) <= .2 for row in rows)
    for field in ["mean_m", "min_m", "peak_8m", "z150"]:
        result["max_delta_" + field] = max(abs(a[field] - b[field]) for row in rows
                                           for a, b in zip(rows[0]["samples"], row["samples"]))
    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--mode", choices=["pairs", "gpu", "close"], default="pairs")
    options = parser.parse_args()
    base = ROOT / ".tools/tmp/swarm1" / time.strftime("%Y%m%d-%H%M%S")
    print(base, flush=True)
    if options.mode != "pairs":
        for mode in FLAGS:
            folder = base / mode
            row = run(folder, mode, trace=options.mode == "gpu", close=options.mode == "close")
            if options.mode == "gpu":
                gpu = row["metal"]
                print("%s   %.2f мс на кадр   %d кадров" % (row["cpu"], gpu["gpu_ms"], gpu["frames"]), flush=True)
        return
    rows = []
    for i, mode in enumerate(["old", "new", "new", "old", "old", "new"]):
        row = run(base / (str(i + 1) + "-" + mode), mode)
        for key in ["cpu", "display", "window", "speed", "low", "scale"]:
            require(not rows or row[key] == rows[0][key], "unmatched " + key)
        rows.append(row)
    result = summarize(rows)
    (base / "summary.json").write_text(json.dumps(result, indent=2))
    print(result["cpu"], "Low 55%" if rows[0]["low"] else "High 100% SMAA")
    for mode, name in [("old", "HQ-14"), ("new", "Новый рой")]:
        r = result[mode]
        print("%s   %.2f мс/шаг   %.2f FPS   %.3f с" % (name, r["cpu_ms"], r["fps"], r["seconds"]))
    print("Ускорение расчёта роя в %.2f раза. Порог для M4 — 3 раза." % result["cpu_gain"])
    print("Максимальная разница среднего пути %.1f см." % (result["max_delta_mean_m"] * 100))
    if not result["clock_ok"]:
        print("Проверь игровые часы. 960 шагов заняли больше или меньше 16 секунд с допуском 0,2 с.")
    if result["max_delta_z150"] or result["max_delta_peak_8m"]:
        print("Плотность или число жуков за линией различаются. Сравни снимки в result.json.")


if __name__ == "__main__":
    main()
