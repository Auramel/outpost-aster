"""Matched live-defence trials. Keep the two machines in separate reports."""
import argparse
import json
import os
from swarm_march import metal_time
from pathlib import Path
import statistics
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "dist/Outpost Aster.app/Contents/MacOS/Форпост Астер"


def run(folder, mode, trace=False):
    folder.mkdir(parents=True)
    tag = {"new": "--swarm-battle", "load": "--swarm-battle", "hybrid": "--hybrid-battle", "old": "--hq14-battle"}[mode]
    args = [APP, "--", "--automated", tag, "--battle-measure"]
    if mode == "load":
        args.append("--battle-1500")
    if trace:
        args.append("--battle-trace")
    print(folder.name, flush=True)
    log = folder / "battle.log"
    with log.open("w") as out:
        app = subprocess.Popen(args, cwd=ROOT, stdout=out, stderr=subprocess.STDOUT,
                               env=dict(os.environ, ASTER_MARCH_DIR=str(folder)))
        deadline = time.monotonic() + 220
        peak = 0
        recorder = None
        try:
            while app.poll() is None:
                if time.monotonic() > deadline:
                    raise RuntimeError(log)
                if trace and not recorder and (folder / "begin").exists():
                    recorder = subprocess.Popen(["xcrun", "xctrace", "record", "--no-prompt", "--template",
                                                 "Metal System Trace", "--output", folder / "gpu.trace",
                                                 "--time-limit", "11s", "--attach", str(app.pid)])
                rss = subprocess.run(["ps", "-o", "rss=", "-p", str(app.pid)], stdout=subprocess.PIPE, text=True)
                if rss.stdout.strip():
                    peak = max(peak, int(rss.stdout))
                time.sleep(.25)
            if app.returncode or trace and (not recorder or recorder.wait(timeout=100)):
                raise RuntimeError(log)
        finally:
            if app.poll() is None:
                app.terminate()
                app.wait(timeout=10)
    text = log.read_text()
    if "BATTLE RESULT " not in text or any(tag in text for tag in ("SCRIPT ERROR", "ERROR:", "WARNING:", "BATTLE FAILED", "Leaked instance:", "still in use at exit")):
        raise RuntimeError(log)
    row = json.loads(text.split("BATTLE RESULT ")[1].splitlines()[0])
    row["peak_rss_mib"] = peak / 1024
    row["mode"] = mode
    if trace:
        row["metal"] = metal_time(folder, app.pid)
        print(row["metal"])
    if row["lost_focus"]:
        print("Окно игры потеряло фокус. Этот запуск исключён.", flush=True)
        return None
    display = row["display"]
    low = row["cpu"].startswith("Apple M1")
    samples = row["samples"]
    if not (row["native"] == (mode != "old") and row["full_native"] == (mode in ("new", "load")) and row["release"] and row["steps"] == 960
            and not row["vsync"] and row["frames"] > 0
            and display["viewport"] == "(3440, 1440)" and display["aa"] == (0 if low else 6)
            and display["internal"] == ("(1892, 792)" if low else "(3440, 1440)")
            and [s["step"] for s in samples] == [0, 240, 480, 720, 960]
            and all(s["pool"] + s["detailed"] + s["killed"] == row["count"] + s["reserves"] and s["awards"] == s["killed"] for s in samples)
            and bool(samples[0]["pool"]) == row["native"] and samples[-1]["mines"] > 0
            and samples[-1]["shots"] > samples[0]["shots"] and samples[-1]["killed"] > samples[0]["killed"]):
        raise RuntimeError(log)
    if row["count"] != (1500 if mode == "load" else 1000):
        raise RuntimeError(log)
    if mode != "load" and any(s["reserves"] != 0 for s in samples):
        raise RuntimeError(log)
    if not row["full_native"] and any(s["actors"] != s["detailed"] or s["bodies"] != s["detailed"]
                                     or s["areas"] != s["detailed"] for s in samples):
        raise RuntimeError(log)
    if row["full_native"] and (any(s["bodies"] or s["areas"] or s["actors"] or s["detailed"] for s in samples)
                               or not samples[-1]["gun_kills"] or not samples[-1]["gun_hits"]
                               or samples[-1]["mean_z"] >= samples[0]["mean_z"] or not samples[-1]["wall_loss"]
                               or mode == "load" and any(s["pool"] != 1500 for s in samples)):
        raise RuntimeError(log)
    (folder / "result.json").write_text(json.dumps(row, indent=2))
    print("%.2f мс/шаг   %.2f FPS   %.2f с" % (row["cpu_ms"], row["fps"], row["seconds"]), flush=True)
    return row


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--modes", nargs="+", choices=["new", "old", "load", "hybrid"],
                        default=["old", "new", "new", "old", "old", "new"])
    parser.add_argument("--trace", action="store_true")
    options = parser.parse_args()
    root = ROOT / ".tools/tmp/swarm21" / time.strftime("%Y%m%d-%H%M%S")
    print(root, flush=True)
    rows = []
    for i, mode in enumerate(options.modes, 1):
        for attempt in range(3):
            suffix = "-retry%d" % attempt if attempt else ""
            row = run(root / ("%d-%s%s" % (i, mode, suffix)), mode, options.trace)
            if row:
                break
        if row is None:
            raise RuntimeError("Окно игры постоянно теряет фокус. Серия прервана.")
        if rows and (rows[0]["cpu"] != row["cpu"] or rows[0]["display"] != row["display"]):
            raise RuntimeError("Разные компьютеры или настройки графики")
        rows.append(row)
    summary = {"cpu": rows[0]["cpu"], "display": rows[0]["display"]}
    for mode in dict.fromkeys(options.modes):
        name = {"old": "HQ-14", "hybrid": "2", "new": "2.1", "load": "2.1 / 1500"}[mode]
        runs = [r for r in rows if r["mode"] == mode]
        stats = {k: statistics.median(r[k] for r in runs) for k in ("cpu_ms", "tick_ms", "fps", "low_fps", "seconds", "p95", "p99", "physics_ms", "peak_rss_mib")}
        stats["clock_ok"] = all(abs(r["seconds"] - 16.) <= .2 for r in runs)
        summary[name] = stats
        print("%s   %.2f мс/шаг   %.2f FPS   %.2f с" % (name, stats["cpu_ms"], stats["fps"], stats["seconds"]))
        if not stats["clock_ok"]:
            print("Игровые часы вышли за допуск 16 ± 0,2 с.")
    (root / "summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
