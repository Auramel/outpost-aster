"""Read the complete log of a Release soak and compare matched, balanced blocks.

Use after stage8_soak.py. Unscored windows remain in the per-round CSV.
The 0.1% tail is available only for pools of at least 10,000 frames. A
pool never crosses a population, load type, quality setting or build.
"""
import argparse
import csv
import json
import re
from pathlib import Path
from itertools import chain
from math import ceil
from statistics import mean, median
from stage8 import D, scale
from stage8_report import check_front, distribution, write_csv


def interrupted(folder, log):
    """Diagnose an ended, rejected run in place. Never certify it as a pass.

    The launcher checks process exit, warnings and target duration before
    the per-window validation loop. A crash or truncated prefix is ineligible.
    """
    lines = log.read_text().splitlines()
    receipt = [m for line in lines if (m := re.fullmatch(r"Elapsed ([0-9.]+) rounds (\d+) resets (\d+)", line))]
    if (len(receipt) != 1 or receipt[0][2] != receipt[0][3]
            or lines[-1] != f"ValueError: {folder}" or "raise ValueError(work)" not in log.read_text()
            or (folder/"complete.json").exists()):
        raise ValueError(f"{folder} no verified post-exit rejection")
    # Original APFS file creation is immediately before Popen. Only use
    # these in-place files, checking the origin against the last RSS sample.
    stamp = (folder/"rss.csv").stat()
    elapsed = float(receipt[0][1])
    if abs(stamp.st_birthtime - (folder/"soak.log").stat().st_birthtime) > .05:
        raise ValueError("Mismatched log creation")
    return dict(epoch=stamp.st_birthtime, elapsed=elapsed, rounds=int(receipt[0][2]),
                min_rounds=192, requested=3600)


def read(name, rejection=None):
    folder = D/name
    if rejection:
        proof = interrupted(folder, rejection)
    else:
        proof = json.loads((folder/"complete.json").read_text())
        if (proof["log_bytes"] != (folder/"soak.log").stat().st_size
                or proof["rss_bytes"] != (folder/"rss.csv").stat().st_size):
            raise ValueError(f"{name} incomplete files")
    with (folder/"rss.csv").open() as stream:
        samples = [(float(r["elapsed"]), float(r["rss_kib"])/1024) for r in csv.DictReader(stream)]
    if (not samples or any(not 0 < v < float("inf") for t,v in samples if t > 1)
            or any(not 0 < b[0]-a[0] <= 6 for a, b in zip(samples, samples[1:]))
            or proof["elapsed"]-samples[-1][0] > 6):
        raise ValueError(f"{name} incomplete RSS")
    if rejection and abs((folder/"rss.csv").stat().st_mtime - samples[-1][0] - proof["epoch"]) > .1:
        raise ValueError("Cannot map original RSS sampling times")
    rounds = []
    arrays = []
    last = 0
    events = []
    with (folder/"soak.log").open() as stream:
        for line in stream:
            for tag in ("RAW_US ", "BATTLE RESULT ", "RESTART "):
                if line.startswith(tag):
                    events.append((tag, json.loads(line[len(tag):])))
            if any(t in line for t in ("ERROR:", "WARNING:", "leaked", "still in use at exit")):
                raise ValueError(line[:240])
    for offset in range(0, len(events), 3):
        part = events[offset:offset+3]
        if [k for k, _ in part] != ["RAW_US ", "BATTLE RESULT ", "RESTART "]:
            raise ValueError(f"{name} unmatched log event {offset}")
        raw, row, reset = (v for _, v in part)
        i = len(rounds)
        now = reset["at_ms"] / 1000
        if (row["key"] != (71,83,101)[i//2%3] or bool(row["roster"][1]) != bool(i%2)
                or reset["turn"] != i+1 or now <= last or row["steps"] != 960
                or not row["maintained"] or row["frames"] != len(raw)
                or min(raw) <= 0 or abs(sum(raw)*1e-6-row["seconds"]) > .001):
            raise ValueError(f"{name} invalid {i+1}")
        check_front(row, 3000, bool(i%2))
        reasons = []
        if row["lost_focus"]:
            reasons.append("focus")
        if abs(row["seconds"] - 16) > .2:
            reasons.append("clock")
        if reasons and not rejection:
            raise ValueError(f"{name} invalid {i+1}: {reasons}")
        try:
            scale.validate_combat(row, True, folder)
        except ValueError:
            if "clock" not in reasons:
                raise
            # This window is already disqualified. Preserve the observed
            # duration and the additional validator failure in the CSV.
            reasons.append("combat_validation")
        if reasons:
            print("REJECT", name, i+1, reasons, row["seconds"])
        # RSS uses parent monotonic time. The engine starts later than Popen.
        delta = reset["epoch"] - proof["epoch"] - now
        start = reset["begin_us"] * 1e-6
        stop = reset["end_us"] * 1e-6
        if i == 0:
            baseline = delta
        if (abs(delta-baseline) > .1 or not last <= start < stop <= now+.001
                or reset["end_us"] - reset["begin_us"] != sum(raw)):
            raise ValueError(f"{name} clock mismatch {i+1}")
        mem = [value for t, value in samples if start+delta < t <= stop+delta and value > 0]
        if len(mem) < 4:
            raise ValueError(f"{name} incomplete RSS {i+1}")
        data = dict(build=name, case="air" if i%2 else "ground", n=row["count"], key=row["key"],
                    seconds=row["seconds"], physics_ms=row["physics_ms"], physics_p99=row["physics_p99"],
                    internal=row["display"]["internal"], rss_mib=median(mem), rss_max=max(mem), **reset,
                    **distribution(raw))
        data.update(lost_focus=row["lost_focus"], gap_ms=round((start-last)*1000,3),
                    eligible=int(not reasons), rejection="+".join(reasons))
        rounds.append(data)
        arrays.append(raw)
        last = now
    if (not rounds or len(rounds) < proof["min_rounds"] or len(rounds) != proof["rounds"] or last < proof["requested"]
            or len({(r["internal"], r["n"]) for r in rounds}) != 1):
        raise ValueError(name)
    if rejection and all(r["eligible"] for r in rounds):
        raise ValueError("Expected at least one rejected interval")
    write_csv(folder/("interrupted.csv" if rejection else "rounds.csv"), rounds)
    print(name, "elapsed", last, "measured", round(sum(r["seconds"] for r in rounds), 3),
          "rounds", len(rounds), "peak RSS MiB", round(max(r[1] for r in samples), 2))
    return rounds, arrays


def block(rounds, arrays, start, stop, label):
    for j in (0, 1):
        ids = range(start+j, stop, 2)
        chosen = [i for i in ids if rounds[i]["eligible"]]
        if len(chosen) != len(ids) and label != "valid_only":
            raise ValueError(f"Unmatched {label} block")
        window = [rounds[i] for i in chosen]
        frames = list(chain.from_iterable(arrays[i] for i in chosen))
        a = window[0]
        record = {k:a[k] for k in ("build","case","n","internal")}
        record.update(period=label, first=window[0]["turn"], last=window[-1]["turn"],
                      windows=len(window), **distribution(frames))
        for key in ("rss_mib", "objects", "orphans", "focus_signals", "nodes", "vram",
                    "resources", "static_bytes", "physics_ms", "physics_p99", "fps", "low", "p99"):
            record["median_" + key] = median(r[key] for r in window)
        if len(frames) >= 10000:
            count = ceil(len(frames) / 1000)
            record.update(slowest=count, low_01=1e6 / mean(sorted(frames)[-count:]))
        yield record


def compare(names, output, rejection=None):
    if rejection and (len(names) != 2 or output.name == "tails.csv"):
        raise ValueError("Use a separate --out for an interrupted candidate")
    groups = [read(name, rejection if i else None) for i, name in enumerate(names)]
    if len({(rows[0]["internal"], rows[0]["n"]) for rows, _ in groups}) != 1:
        raise ValueError("Mismatched profile or size")
    common = min(len(rows)//6*6 for rows, _ in groups)
    if common < 18:
        raise ValueError("Need warmup, early and late cycles")
    stats = []
    for rounds, arrays in groups:
        end = len(rounds)//6*6
        span = min(18, (end-6)//12*6)
        full = "all" if all(r["eligible"] for r in rounds[:end]) else "valid_only"
        for start, stop, period in ((0, common, "paired"), (0, end, full),
                                    (6, 6+span, "early"), (end-span, end, "late")):
            if stop > start:
                stats.extend(block(rounds, arrays, start, stop, period))
    write_csv(output, stats)
    for r in stats:
        print(r["build"], r["case"], r["period"], r["frames"],
              *(round(r[k],2) if k in r else "n/a" for k in ("fps", "low", "low_01", "p99", "median_rss_mib")))


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("names", nargs="+")
    cli.add_argument("--out", default="tails.csv")
    cli.add_argument("--diagnose", type=Path, help="Launcher log for a rejected second series of 192 restarts. Never produces a pass.")
    args = cli.parse_args()
    compare(args.names, D/args.out, args.diagnose)
