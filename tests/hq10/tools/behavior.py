"""Summarize diagnostic HQ-10 sieges separately from release timings.

Run from the task directory created by tests/hq10/prepare.py.

    python3.13 -B tools/behavior.py siege/DB/.tools/tmp/hq10/siege results71 \
        --a control1 --b candidate1 --key 71

Use shadow runs for A. The first provides the contact breakdown for each case.
Run once per key. Omit --b to record only the reference results.
"""
import argparse
import csv
import json
from pathlib import Path
import statistics
import sys

HERE = Path(__file__).resolve().parent
HQ = HERE.parent
ROOT = HQ.parents[2]
if HERE.name != "tools" or HQ.parent != ROOT / ".tools/tmp" or not (ROOT / "project.godot").is_file():
    raise SystemExit("Copy tests/hq10/tools to .tools/tmp/<task>/tools before running this report.")

sys.path.insert(0, str(ROOT / "tests"))
from hq10_report import behavior, require


def compact(path):
    field = json.loads(path.read_bytes())
    siege = field["siege"]
    require(not siege["issues"] and siege["collision_shapes"] == 16
            and siege["steps"]["wall_segments"] >= 0, str(path))
    window = siege["window"]["end"]
    snapshot = window["counts"]
    require(window["ready"] and snapshot["ground"] > 0 and window["shadow"] != window["fast"], str(path))
    require(siege["initial"]["kills"] == 0 and siege["award_count"] == siege["final"]["kills"], "awards")

    metrics = behavior(field)
    roster = metrics.pop("roster")
    ambient = metrics.pop("ambient")
    series = metrics.pop("series")
    meta = field["meta"]
    metadata = {
        "key": meta["key"], "mode": meta["mode"], "defense": meta["defense"], "sample": meta["sample"],
        "ambient": ambient, "roster": roster, "initial": siege["initial"],
    }
    for key in ("first_strike", "first_ground_wall_strike", "first_wall_strike", "first_intrusion"):
        metrics[key] = None if siege[key] is None else round(siege[key] - meta["contact"], 3)
    for key in ("attacks", "by_target", "by_kind", "bo_awards", "core_damage", "core_repair"):
        metrics[key] = siege[key]

    # Repeated damage after partial repairs can drop the same section to zero
    # several times. Keep the event totals and distinct section counts separate.
    walls = siege["walls"].values()
    base = field["samples"][-1]["base"]
    metrics.update(final=siege["final"], entered=siege["steps"]["entries"],
                   unique_destroyed=sum(1 for row in walls if row["destroyed"]),
                   unique_repaired=sum(1 for row in walls if row["repair"]),
                   blocking=sum(int(bool(row["blocking"])) for row in walls),
                   counts=base["shots"], hmg=base["hmg"])
    metrics["shots"] = sum(metrics["counts"].values())
    return {"meta": metadata, "series": series, "metrics": metrics, "window": window, "log": path.name}


def leaves(data, stem=""):
    if isinstance(data, dict):
        for key, value in data.items():
            yield from leaves(value, f"{stem}.{key}" if stem else key)
    elif isinstance(data, list):
        for index, value in enumerate(data):
            yield from leaves(value, f"{stem}.{index}")
    else:
        yield stem, data


def distance(a, b, key):
    # Booleans and missing observations are categorical, including lost battles.
    if any(type(x) not in (int, float) for x in a + b):
        return dict(a=a, b=b, alert=any(x not in a for x in b))
    x, y = statistics.median(a), statistics.median(b)
    span = max(a) - min(a)
    quantum = 2 if key.endswith(("t50", "first", "intrusion", "strike")) else 1
    margin = max(span, quantum)
    low, high = min(a) - margin, max(a) + margin
    return dict(a=x, b=y, change=round(y - x, 4), envelope=[low, high], alert=not low <= y <= high)


def compare(ref, trial):
    require(all(run["meta"] == ref[0]["meta"] for run in ref + trial), "different input")
    a = [dict(leaves(run["metrics"])) for run in ref]
    b = [dict(leaves(run["metrics"])) for run in trial]
    report = {}
    for key in sorted({k for row in a + b for k in row}):
        report[key] = distance([row.get(key) for row in a], [row.get(key) for row in b], key)

    streak = {}
    shifts = []
    series = {}
    for step in sorted(ref[0]["series"]):
        samples = [dict(leaves(run["series"][step])) for run in ref + trial]
        series[step] = {}
        for key in samples[0]:
            values = [row[key] for row in samples]
            delta = distance(values[:len(ref)], values[len(ref):], key)
            series[step][key] = delta
            sign = 1 if delta["change"] > 0 else (-1 if delta["change"] < 0 else 0)
            previous = streak.get(key, 0)
            if delta["alert"]:
                streak[key] = sign if previous * sign <= 0 else previous + sign
            else:
                streak[key] = 0
            if abs(streak[key]) == 3:
                shifts.append((step, key, streak[key]))
    return dict(metrics=report, series=series, systematic=shifts,
                alerts=[key for key, item in report.items() if item["alert"]])


def contacts(output, reference):
    writer = csv.writer(output)
    writer.writerow("kind state zone reason steps reference_us probe_us intersect test_move slide".split())
    for key, row in sorted(reference["window"]["by_kind_state_zone_reason"].items()):
        writer.writerow(key.split("/") + row)


def output_path(path):
    # A report prefix may be reused, but must never redirect output to the source tree.
    require(path.resolve().is_relative_to(HQ) and not path.is_symlink()
            and (not path.exists() or path.stat().st_nlink == 1), f"unsafe report path: {path}")
    return path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("prefix", type=Path)
    parser.add_argument("--a", nargs="+", required=True)
    parser.add_argument("--b", nargs="*")
    parser.add_argument("--key", type=int, default=71)
    args = parser.parse_args()
    require(len(set(args.a + (args.b or []))) == len(args.a) + len(args.b or []), "duplicate label")
    summary = output_path(args.prefix.with_suffix(".json"))
    seen = set()
    result = {}
    for case in ("heavy", "mixed"):
        def load(tag, fast):
            path = args.folder / f"{tag}-{case}-{args.key}.json"
            identity = (path.stat().st_dev, path.stat().st_ino)
            require(path.resolve().parent == args.folder.resolve() and identity not in seen, "duplicate input")
            seen.add(identity)
            row = compact(path)
            meta, window = row["meta"], row["window"]
            expected = ("storm", "heavy") if case == "heavy" else ("mixed", "full")
            require((meta["mode"], meta["defense"]) == expected and meta["key"] == args.key, "wrong scenario")
            require(window["fast"] == fast and window["shadow"] != fast, "wrong comparison group")
            if not fast:
                counts = window["counts"]
                require(not any(counts[k] for k in ("unsafe", "missing", "over4mm", "packet_mismatch"))
                        and window["height_mm_n_p95_max"][0] > 0 and window["height_mm_n_p95_max"][-1] < 4,
                        "failed shadow safety checks")
            return row

        a = [load(tag, False) for tag in args.a]
        b = [load(tag, True) for tag in (args.b or [])]
        result[case] = {"A": a, "B": b}
        if b:
            comparison = compare(a, b)
            result[case]["compare"] = comparison
            alerts = comparison["alerts"]
            print(case, "alerts", len(alerts), alerts[:15], comparison["systematic"])
        table = output_path(args.prefix.with_name(f"{args.prefix.name}-{case}-contacts.csv"))
        with table.open("w", newline="") as output:
            contacts(output, a[0])
        for run in a + b:
            metrics = run["metrics"]
            counts = run["window"]["counts"]
            print(run["log"], metrics["attacks"], metrics["final"]["kills"], metrics["shots"],
                  metrics["first_strike"], metrics["ground_z100"]["t50"], metrics["intrusion"],
                  metrics["width_mean"], metrics["front_mean"], counts["open"] + counts["near"], counts["ground"])
    summary.write_text(json.dumps(result, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
