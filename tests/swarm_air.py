"""Release air trials. Keep profiling outside the three normal runs."""
import argparse
import json
from pathlib import Path
import subprocess
import time
from swarm_battle import APP, ROOT, run, wait_for_idle

CASES = ("500", "mixed", "steady", "all", "breach", "storm")


def validate(case, row, low, log):
    roster = [718, 260, 20, 22, 150, 60, 75, 165, 0, 0, 0, 30]
    if case == "500":
        roster = [n if k in (1, 4, 5, 11) else 0 for k, n in enumerate(roster)]
    if case == "all":
        roster[8:11] = [1, 1, 1]
    samples = row["samples"]
    display = dict(viewport="(3440, 1440)", internal="(1892, 792)" if low else "(3440, 1440)",
                   aa=0 if low else 6, upscale=1 if low else 0)
    if not (row["native"] and row["full_native"] and row["release"] and row["frames"] > 0
            and not row["vsync"] and row["display"] == display and "Metal " in log.read_text()
            and "Forward+" in log.read_text() and row["native_us"]["steps"] == row["steps"] == 960
            and row["roster"] == roster and row["count"] == sum(roster)
            and row["maintained"] == (case == "steady") and abs(row["seconds"] - 16) <= .2
            and [s["step"] for s in samples] == [0, 240, 480, 720, 960]):
        raise RuntimeError(f"Display, clock or roster: {log}")
    for s in samples:
        c = s["composition"]
        f = s["flight"]
        if not (sum(c) == s["pool"] and len(c) == len(roster) and all(n <= cap for n, cap in zip(c, roster))
                and sum(c[k] for k in (1, 4, 5, 11)) == s["flyers"] and not s["loss"]
                and f["active_passengers"] <= min(c[0], c[5]) and f["player_dives"] <= 3
                and f["air_steps"] == s["step"] + 60 and s["awards"] + s["unawarded"] == s["killed"]
                and s["pool"] + s["killed"] == row["count"] + s["reserves"]
                and not (s["detailed"] or s["actors"] or s["areas"] or s["bodies"])
                and (c == roster if case == "steady" else not s["reserves"])
                and (case == "storm" or not s["storm_active"])):
            raise RuntimeError(f"Lifecycle: {log} at step {s['step']}")
    begin, end = samples[0], samples[-1]
    if not (begin["flyers"] and end["gun_kills"] and end["gun_hits"] and end["shots"] > begin["shots"]
            and end["killed"] > begin["killed"] and end["hp_loss"] > 0
            and (case != "breach" or end["flight"]["deliveries"] > 0 and end["wall"] <= 0)
            and (case != "storm" or not begin["storm_active"] and end["storm_active"]
                 and not end["flyers"] and not end["flight"]["active_passengers"])):
        raise RuntimeError(f"Combat: {log}")
    row["mode"] = case
    row["approach_mps"] = (begin["mean_z"] - end["mean_z"]) / row["seconds"]


def series(folder, app, cases, profiles, repeat, trace, operator_eye=False):
    for i in range(repeat):
        for j, case in enumerate(cases[::(-1 if i % 2 else 1)]):
            for low in profiles[::(-1 if (i + j) % 2 else 1)]:
                tag = ("operator-" if operator_eye else "") + case + ("L" if low else "H") + ("T" if trace else str(i))
                for attempt in range(5):
                    path = folder / (tag + str(attempt))
                    if (path / "result.json").is_file():
                        existing = json.loads((path / "result.json").read_text())
                        validate(case, existing, low, path / "battle.log")
                        if bool(existing.get("metal")) != trace or existing["build"] != str(app):
                            raise RuntimeError(path)
                        break
                    if path.exists():
                        continue
                    wait_for_idle()
                    status = subprocess.check_output(["ps", "-A", "-o", "%cpu=,comm="], text=True, errors="replace")
                    print(time.ctime(), sorted([(float(x.split()[0]), x.split("/")[-1]) for x in status.splitlines()
                                              if x.strip() and float(x.split()[0]) >= 20], reverse=True)[:6], flush=True)
                    try:
                        extra = ["--air-" + case] + (["--battle-operator-eye"] if operator_eye else [])
                        row = run(path, "load", trace, app, i, low, extra=extra,
                                  validate=lambda r, l, p: validate(case, r, l, p))
                    except RuntimeError as err:
                        # Some older builds may miss the last post-draw callback.
                        # Reject them entirely. Keep diagnostics and never retry a game error.
                        text = (path / "battle.log").read_text()
                        if ("BATTLE FAILED incomplete combat window" not in text
                                or any(s in text for s in ["ERROR:", "WARNING:", "leaked", "CrashHandler"])
                                or '"step":960' not in text):
                            raise
                        print("Excluded incomplete window", err, flush=True)
                        continue
                    if row:
                        break
                else:
                    raise RuntimeError("Lost focus or invalid trials: " + tag)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--low", action="store_true")
    parser.add_argument("--both", action="store_true")
    parser.add_argument("--operator-eye", action="store_true")
    parser.add_argument("--trace", action="store_true")
    parser.add_argument("--repeat", type=int)
    parser.add_argument("--out", type=Path)
    parser.add_argument("--executable", type=Path, default=APP)
    parser.add_argument("--cases", choices=CASES, nargs="+", default=CASES)
    args = parser.parse_args()
    base = args.out or ROOT / ".tools/tmp/swarm4" / time.strftime("%Y%m%d-%H%M%S")
    print(base, flush=True)
    series(base, args.executable, args.cases, [False, True] if args.both else [args.low],
           args.repeat or (1 if args.trace else 3), args.trace, args.operator_eye)
