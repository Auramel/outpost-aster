"""Matched live-defence trials. Keep the two machines in separate reports."""
import json
from pathlib import Path
import statistics
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "dist/Outpost Aster.app/Contents/MacOS/Форпост Астер"


def run(folder, mode):
    folder.mkdir(parents=True)
    tag = "--swarm-battle" if mode == "new" else "--hq14-battle"
    print(folder.name, flush=True)
    log = folder / "battle.log"
    with log.open("w") as out:
        subprocess.run([APP, "--", "--automated", tag, "--battle-measure"], cwd=ROOT, timeout=220,
                       stdout=out, stderr=subprocess.STDOUT, check=True)
    text = log.read_text()
    if "BATTLE RESULT " not in text or "SCRIPT ERROR" in text or "BATTLE FAILED" in text:
        raise RuntimeError(log)
    row = json.loads(text.split("BATTLE RESULT ")[1].splitlines()[0])
    if row["lost_focus"]:
        print("Окно игры потеряло фокус. Этот запуск исключён.", flush=True)
        return None
    display = row["display"]
    low = row["cpu"].startswith("Apple M1")
    samples = row["samples"]
    if not (row["native"] == (mode == "new") and row["release"] and row["steps"] == 960
            and not row["vsync"] and row["frames"] > 0
            and display["viewport"] == "(3440, 1440)" and display["aa"] == (0 if low else 6)
            and display["internal"] == ("(1892, 792)" if low else "(3440, 1440)")
            and [s["step"] for s in samples] == [0, 240, 480, 720, 960]
            and all(s["pool"] + s["detailed"] + s["killed"] == 1000 and s["awards"] == s["killed"] for s in samples)
            and bool(samples[0]["pool"]) == row["native"] and samples[-1]["mines"] > 0
            and samples[-1]["shots"] > samples[0]["shots"] and samples[-1]["killed"] > samples[0]["killed"]):
        raise RuntimeError(log)
    (folder / "result.json").write_text(json.dumps(row, indent=2))
    print("%.2f мс/шаг   %.2f FPS   %.2f с" % (row["cpu_ms"], row["fps"], row["seconds"]), flush=True)
    return row


def main():
    root = ROOT / ".tools/tmp/swarm2" / time.strftime("%Y%m%d-%H%M%S")
    print(root, flush=True)
    rows = []
    for i, mode in enumerate(["old", "new", "new", "old", "old", "new"], 1):
        for attempt in range(3):
            suffix = "-retry%d" % attempt if attempt else ""
            row = run(root / ("%d-%s%s" % (i, mode, suffix)), mode)
            if row:
                break
        if row is None:
            raise RuntimeError("Окно игры постоянно теряет фокус. Серия прервана.")
        if rows and (rows[0]["cpu"] != row["cpu"] or rows[0]["display"] != row["display"]):
            raise RuntimeError("Разные компьютеры или настройки графики")
        rows.append(row)
    summary = {"cpu": rows[0]["cpu"], "display": rows[0]["display"]}
    for native, name in [(False, "HQ-14"), (True, "Новый рой")]:
        runs = [r for r in rows if r["native"] == native]
        stats = {k: statistics.median(r[k] for r in runs) for k in ("cpu_ms", "tick_ms", "fps", "low_fps", "seconds")}
        stats["clock_ok"] = all(abs(r["seconds"] - 16.) <= .2 for r in runs)
        summary[name] = stats
        print("%s   %.2f мс/шаг   %.2f FPS   %.2f с" % (name, stats["cpu_ms"], stats["fps"], stats["seconds"]))
        if not stats["clock_ok"]:
            print("Игровые часы вышли за допуск 16 ± 0,2 с.")
    (root / "summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
