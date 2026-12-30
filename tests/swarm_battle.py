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
BINARY = "Contents/MacOS/Форпост Астер"
APP = ROOT / "dist/Outpost Aster.app" / BINARY


GROUND = {"front": ["--ground-horde"], "natural": ["--ground-horde", "--ground-natural"],
          "breach": ["--ground-breach"], "all": ["--ground-all"]}


def wait_for_idle():
    # Ignore system compositors. Give other game builds and render jobs a
    # chance to finish without modifying the user's processes or windows.
    deadline = time.monotonic() + 300
    quiet_since = None
    names = {"Godot", "Форпост Астер", "clang", "clang++", "clang-17", "xctrace",
             "Blender", "blender", "python3.13", "Python", "ffmpeg", "movie"}
    while True:
        listing = subprocess.check_output(["ps", "-A", "-o", "pid=,%cpu=,comm="], text=True, errors="replace")
        busy = []
        for line in listing.splitlines():
            fields = line.strip().split(None, 2)
            if len(fields) != 3 or int(fields[0]) == os.getpid():
                continue
            name = Path(fields[2]).name
            if name in names and float(fields[1]) >= 20:
                busy.append(name)
        if not busy:
            if quiet_since is None:
                quiet_since = time.monotonic()
            elif time.monotonic() - quiet_since >= 2.:
                return
            time.sleep(.5)
            continue
        quiet_since = None
        if time.monotonic() > deadline:
            raise TimeoutError("Active workloads: " + str(busy))
        print("Waiting for", busy, flush=True)
        time.sleep(3)


def check_ground(row, scenario, log):
    roster = [1032, 0, 32, 35, 0, 0, 120, 263, 0, 0, 0, 0, 18]
    if scenario == "all":
        roster[8:11] = [1, 1, 1]
    if (row["roster"] != roster or row["maintained"] != (scenario == "front")
            or row["native_us"]["steps"] != 960):
        raise RuntimeError(f"Состав или шаги симуляции {log}")
    for sample in row["samples"]:
        live = sample["composition"]
        if (sample["storm"] != 1 or sum(live) != sample["pool"] or len(live) != len(roster)
                or any(n > cap for n, cap in zip(live, roster))
                or (live != roster if scenario == "front" else sample["reserves"] != 0)):
            raise RuntimeError(f"Восполнение или погода {log}")
    if scenario == "breach" and row["samples"][-1]["wall"] > 0:
        raise RuntimeError(f"Ворота {log}")


def run(folder, mode, trace=False, executable=APP, pair=None, low=False, ground=None,
        extra=(), validate=None):
    folder.mkdir(parents=True)
    tag = {"new": "--swarm-battle", "load": "--swarm-battle", "hybrid": "--hybrid-battle", "old": "--hq14-battle"}[mode]
    args = [executable, "--", "--automated", tag, "--battle-measure"]
    if mode == "load":
        args.append("--battle-1500")
    if ground:
        if mode != "load":
            raise ValueError(ground)
        args.extend(GROUND[ground])
    args.extend(extra)
    if low:
        args.append("--battle-low")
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
                    # On the mixed front, exporting the trace can saturate
                    # the CPU. Keep recording until the full app window ends.
                    duration = "16s" if any(flag.startswith("--air-") for flag in extra) else "11s"
                    recorder = subprocess.Popen(["xcrun", "xctrace", "record", "--no-prompt", "--template",
                                                 "Metal System Trace", "--output", folder / "gpu.trace",
                                                 "--time-limit", duration, "--attach", str(app.pid)])
                rss = subprocess.run(["ps", "-o", "rss=", "-p", str(app.pid)], stdout=subprocess.PIPE, text=True)
                if rss.stdout.strip():
                    peak = max(peak, int(rss.stdout))
                time.sleep(.25)
            if app.returncode:
                raise RuntimeError(f"Игра завершилась с кодом {app.returncode}, журнал {log}")
            if trace and (not recorder or recorder.wait(timeout=180)):
                raise RuntimeError(f"Не удалось записать Metal System Trace, журнал {log}")
        finally:
            for process in (recorder, app):
                if process and process.poll() is None:
                    process.terminate()
                    try:
                        process.wait(timeout=10)
                    except subprocess.TimeoutExpired:
                        process.kill()
                        process.wait()
    text = log.read_text()
    problems = ("SCRIPT ERROR", "ERROR:", "WARNING:", "BATTLE FAILED", "Leaked instance:",
                "ObjectDB instances leaked", "still in use at exit", "CrashHandlerException")
    if text.count("BATTLE RESULT ") != 1 or any(problem in text for problem in problems):
        raise RuntimeError(log)
    row = json.loads(text.split("BATTLE RESULT ")[1].splitlines()[0])
    row["peak_rss_mib"] = peak / 1024
    row["mode"] = ground or mode
    row["build"] = str(executable)
    row["pair"] = pair
    if trace:
        row["metal"] = metal_time(folder, app.pid)
        print(row["metal"])
    if row["lost_focus"]:
        print("Окно игры потеряло фокус. Этот запуск исключён.", flush=True)
        return None
    display = row["display"]
    low = low or row["cpu"].startswith("Apple M1")
    if low and display["internal"] != "(1892, 792)":
        raise RuntimeError(f"Ожидался Low. Проверьте поддержку --battle-low в {executable}, журнал {log}")
    samples = row["samples"]
    if validate:
        validate(row, low, log)
        (folder / "result.json").write_text(json.dumps(row, ensure_ascii=False, indent=2))
        print("%.2f мс/шаг   %.2f FPS   %.2f с" % (row["cpu_ms"], row["fps"], row["seconds"]), flush=True)
        return row
    if not (row["native"] == (mode != "old") and row["full_native"] == (mode in ("new", "load")) and row["release"] and row["steps"] == 960
            and not row["vsync"] and row["frames"] > 0
            and display["viewport"] == "(3440, 1440)" and display["aa"] == (0 if low else 6)
            and display["internal"] == ("(1892, 792)" if low else "(3440, 1440)")
            and display["upscale"] == (1 if low else 0)
            and [s["step"] for s in samples] == [0, 240, 480, 720, 960]
            and all(s["pool"] + s["detailed"] + s["killed"] == row["count"] + s["reserves"] and s["awards"] == s["killed"] for s in samples)
            and bool(samples[0]["pool"]) == row["native"] and samples[-1]["mines"] > 0
            and samples[-1]["shots"] > samples[0]["shots"] and samples[-1]["killed"] > samples[0]["killed"]):
        raise RuntimeError(log)
    if ground:
        check_ground(row, ground, log)
    if row["count"] != (1503 if ground == "all" else 1500 if mode == "load" else 1000):
        raise RuntimeError(log)
    if mode != "load" and any(s["reserves"] != 0 for s in samples):
        raise RuntimeError(log)
    if not row["full_native"] and any(s["actors"] != s["detailed"] or s["bodies"] != s["detailed"]
                                     or s["areas"] != s["detailed"] for s in samples):
        raise RuntimeError(log)
    if row["full_native"] and (any(s["bodies"] or s["areas"] or s["actors"] or s["detailed"] for s in samples)
                               or not samples[-1]["gun_kills"] or not samples[-1]["gun_hits"]
                               or samples[-1]["mean_z"] >= samples[0]["mean_z"] or not samples[-1]["wall_loss"]
                               or mode == "load" and ground in (None, "front") and any(s["pool"] != 1500 for s in samples)):
        raise RuntimeError(log)
    # Change of the live population's mean depth per simulated second.
    # Deaths and reinforcements affect this too, unlike individual speed.
    row["approach_mps"] = (samples[0]["mean_z"] - samples[-1]["mean_z"]) * 60 / row["steps"]
    (folder / "result.json").write_text(json.dumps(row, ensure_ascii=False, indent=2))
    print("%.2f мс/шаг   %.2f FPS   %.2f с" % (row["cpu_ms"], row["fps"], row["seconds"]), flush=True)
    return row


def schedule(parser, options):
    if not options.baseline:
        modes = options.modes or ["old", "new", "new", "old", "old", "new"]
        return [(mode, APP, None) for mode in modes]
    baseline = options.baseline.expanduser().resolve() / BINARY
    for executable in (baseline, APP):
        if not executable.is_file() or not os.access(executable, os.X_OK):
            parser.error("Не найден исполняемый файл сборки " + str(executable))
    if baseline.samefile(APP):
        parser.error("Для сравнения нужны две разные сборки.")
    modes = options.modes or ["new", "load"]
    if not set(modes) <= {"new", "load"}:
        parser.error("С --baseline доступны только new и load.")
    jobs = []
    order = [baseline, APP]
    pairs = 1 if options.trace else 3
    for mode in dict.fromkeys(modes):
        for pair in range(1, pairs + 1):
            jobs.extend((mode, executable, pair) for executable in order)
            order.reverse()
    return jobs


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--modes", nargs="+", choices=["new", "old", "load", "hybrid"])
    parser.add_argument("--trace", action="store_true")
    parser.add_argument("--low", action="store_true", help="Профиль Low на M4. В паре обе сборки должны поддерживать --battle-low.")
    parser.add_argument("--baseline", type=Path, help="Сборка 2.2 (.app) для трёх пар с 2.3, с --trace одна пара")
    options = parser.parse_args()
    jobs = schedule(parser, options)
    root = ROOT / ".tools/tmp/swarm23" / time.strftime("%Y%m%d-%H%M%S")
    print(root, flush=True)
    rows = []
    for i, (mode, executable, pair) in enumerate(jobs, 1):
        version = "2.3" if executable == APP else "2.2"
        label = "%d-%s" % (i, mode)
        if pair:
            label += "-%s-pair%d" % (version, pair)
        for attempt in range(3):
            suffix = "-retry%d" % attempt if attempt else ""
            row = run(root / (label + suffix), mode, options.trace, executable, pair, low=options.low)
            if row:
                break
        if row is None:
            raise RuntimeError("Окно игры постоянно теряет фокус. Серия прервана.")
        if rows and (rows[0]["cpu"] != row["cpu"] or rows[0]["display"] != row["display"]):
            raise RuntimeError("Разные компьютеры или настройки графики")
        rows.append(row)
    summary = {"cpu": rows[0]["cpu"], "display": rows[0]["display"]}
    for mode, build in dict.fromkeys((r["mode"], r["build"]) for r in rows):
        version = "2.3" if build == str(APP) else "2.2"
        name = {"old": "HQ-14", "hybrid": "2", "new": version, "load": version + " / 1500"}[mode]
        runs = [r for r in rows if r["mode"] == mode and r["build"] == build]
        stats = {k: statistics.median(r[k] for r in runs) for k in ("cpu_ms", "tick_ms", "fps", "low_fps", "seconds", "p95", "p99", "physics_ms", "physics_p99", "peak_rss_mib", "approach_mps")}
        # Older builds may omit new counters. Keep their medians separate by build.
        extra = {}
        for key in runs[0]:
            if key not in stats and key not in ("pair", "count", "lost_focus", "vsync", "steps", "frames"):
                if all(type(r.get(key)) in (int, float) for r in runs):
                    extra[key] = statistics.median(r[key] for r in runs)
        stats.update(extra)
        stats["runs"] = len(runs)
        stats["samples"] = [{k: statistics.median(s[k] for s in group) for k in group[0]}
                            for group in zip(*(r["samples"] for r in runs))]
        for key in ("draws", "triangles"):
            stats[key] = statistics.median(s[key] for r in runs for s in r["samples"])
        if options.trace:
            stats["gpu_ms"] = statistics.median(r["metal"]["gpu_ms"] for r in runs)
        stats["clock_ok"] = all(abs(r["seconds"] - 16.) <= .2 for r in runs)
        summary[name] = stats
        print("%s   %.2f мс/шаг   %.2f FPS   %.2f с" % (name, stats["cpu_ms"], stats["fps"], stats["seconds"]))
        if extra:
            print("   ".join(f"{key}={value:.3f}" for key, value in extra.items()))
        if not stats["clock_ok"]:
            print("Игровые часы вышли за допуск 16 ± 0,2 с.")
    (root / "summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
