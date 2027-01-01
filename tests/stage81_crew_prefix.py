"""Diagnostic frame costs before the first loss, from archived G15 windows only.

  python3.13 -B scripts/oa_workspace.py run --task garrison81 --expect-gb .02 -- python3.13 -B tests/stage81_crew_prefix.py people81 [--candidate answer81]

No new game runs. The G15 report retains sole authority over the complete
960-step comparisons. Shorter prefixes cannot establish an acceptance result.
"""

import argparse
import json
import os
from pathlib import Path
from statistics import mean, median

import garrison_measure as gm
import stage81_report as archive
import stage81_series as series

ENDS = (240, 480, 720)
FIELDS = ("key", "machine", "opening", "guns_initial", "stock0", "pre_shipments", "shipments")
METRICS = ("wall_ms", "p50_ms", "p95_ms", "p99_ms", "cpu_ms", "physics_ms")
PAIRS = (("A", "B0"), ("A", "B19"), ("B0", "B15"), ("B0", "Bsim"),
         ("B0", "B19"), ("Bsim", "B19"), ("B15", "B19"))


def read(name, candidate):
    if not name.isidentifier():
        raise ValueError(name)
    path = archive.OUT / name
    if path.resolve() != path or not (path / "disk.json").is_file():
        raise ValueError("Expected an archived G15 series at " + str(path))
    # Recheck plan, manifest, every full-length window, machine and roster.
    data = archive.read(path, candidate)
    result = {}
    for key, rows in data.items():
        quality, case, n, build = key
        if case not in series.GRID["core"][0] or n not in series.GRID["core"][1]:
            continue
        if tuple(r["key"] for r in rows) != series.KEYS:
            raise ValueError((key, "Missing or unordered seed"))
        for r in rows:
            source = path / r["raw_path"]
            log = source.parent / "battle.log"
            if log.resolve() != log or not log.is_relative_to(path):
                raise ValueError(log)
            text = log.read_text()
            timing = gm.stage8_report.line(text, "CPU_US")
            (first, last), focused = gm.stage8_report.line(text, "CPU_RANGE")
            edges = r["_timeline"]
            frames = [edge["frame"] for edge in edges]
            if (not focused or frames[0] != first or frames[-1] != last or last-first != len(r["_raw"])
                    or [x["tick"] for x in edges] != list(gm.STEPS)
                    or any(b <= a for a, b in zip(frames, frames[1:]))):
                raise ValueError(log)
            r["_cpu"] = timing[3*first:3*last:3]
            r["_physics"] = timing[3*first+1:3*last:3]
            r["_digest"] = gm.digest(log)
            r["_series"] = name
        result[quality, case, n, build] = rows
    return result


def exclusion(row, tick):
    for edge in row["_timeline"]:
        if edge["tick"] > tick:
            break
        if edge["staff"] != gm.STAFF[row["build"]] or edge["losses"] or edge["arrivals"]:
            return "roster"
        if edge["empty_person_s"]:
            return "ammunition"
    return ""


def prefix(row, tick):
    # The 240-step samples are taken by _physics_process before _process
    # appends that frame. Exclude the frame in progress (possibly multiple
    # steps). Include no time after the last known full-roster boundary.
    edges = row["_timeline"]
    boundary = edges[gm.STEPS.index(tick)]
    n = boundary["frame"] - edges[0]["frame"]
    raw = row["_raw"][:n]
    if tick not in ENDS or not 0 < n < len(row["_raw"]) or exclusion(row, tick):
        raise ValueError((row["tag"], tick))
    dist = gm.stage8_report.distribution(raw)
    return dict(frames=n, seconds=sum(raw)/1e6, guard_shots=boundary["guard_shots"],
                wall_ms=mean(raw)/1000, p50_ms=dist["p50"], p95_ms=dist["p95"], p99_ms=dist["p99"],
                cpu_ms=mean(row["_cpu"][:n])/1000, physics_ms=mean(row["_physics"][:n])/1000)


def compare(left, right, tick):
    if any(tuple(r["key"] for r in group) != series.KEYS for group in (left, right)):
        raise ValueError("Three ordered G15 seeds are required")
    common = ("quality", "case", "n")
    ident = {k:left[0][k] for k in common}
    if any(any(r[k] != ident[k] for k in common) for r in left+right):
        raise ValueError("Mixed scenarios")
    details = []
    summary = dict(**ident, before_tick=tick, usage="diagnostic_only",
                   source=left[0]["_series"]+"/"+left[0]["build"],
                   dest=right[0]["_series"]+"/"+right[0]["build"])
    for a, b in zip(left, right, strict=True):
        row = dict(**summary, key=a["key"], tag0=a["tag"], tag1=b["tag"],
                   window_reason0=exclusion(a,960), window_reason1=exclusion(b,960))
        why = [field for field in FIELDS if a[field] != b[field]]
        for k, item in enumerate((a, b)):
            reason = exclusion(item, tick)
            if reason:
                why.append(f"{reason}_{k}")
            elif (item["case"] == "air" and gm.STAFF[item["build"]]
                  and not item["_timeline"][gm.STEPS.index(tick)]["guard_shots"]):
                why.append(f"no_fire_{k}")
        row["excluded"] = ",".join(why)
        if not why:
            x, y = prefix(a,tick), prefix(b,tick)
            for key in x:
                row[key+"0"] = x[key]
                row[key+"1"] = y[key]
            for metric in METRICS:
                row[metric+"_delta"] = y[metric]-x[metric]
            row["wall_pct"] = 100*(y["wall_ms"]/x["wall_ms"]-1)
        details.append(row)
    summary["excluded"] = " ".join(f'{r["key"]}({r["excluded"]})' for r in details if r["excluded"])
    if not summary["excluded"]:
        for k in (0, 1):
            summary[f"frames{k}"] = sum(row[f"frames{k}"] for row in details)
            summary[f"guard_shots{k}"] = sum(row[f"guard_shots{k}"] for row in details)
        durations = [row[f"seconds{k}"] for row in details for k in (0,1)]
        summary.update(min_s=min(durations), max_s=max(durations))
        for key in ["wall_pct"] + [metric+"_delta" for metric in METRICS]:
            summary[key] = median(row[key] for row in details)
    return summary, details


def pairs(baseline, candidate=None):
    for quality in series.PROFILES:
        for case in series.GRID["core"][0]:
            for n in series.GRID["core"][1]:
                key = quality, case, n
                for a, b in PAIRS:
                    yield baseline[(*key,a)], baseline[(*key,b)]
                if candidate is not None:
                    yield candidate[(*key,"B0")], candidate[(*key,"B19")]
                    for build in ("B0", "B19"):
                        yield baseline[(*key,build)], candidate[(*key,build)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline")
    parser.add_argument("--candidate")
    args = parser.parse_args()
    task = os.environ.get("OA_RUN_ID")
    if not task:
        parser.error("Use oa_workspace.py run --task garrison81")
    dest = Path(os.environ["OA_RESULTS_DIR"])
    if dest.resolve() != gm.ROOT / ".tools/results/garrison81" / task:
        parser.error("Unexpected task path")
    baseline = read(args.baseline, False)
    candidate = read(args.candidate, True) if args.candidate else None
    samples, summary = [], []
    for left, right in pairs(baseline, candidate):
        for tick in ENDS:
            entry, rows = compare(left, right, tick)
            samples.extend(rows)
            summary.append(entry)
    dest.mkdir(parents=True)
    gm.stage8_report.write_csv(dest/"prefix-seeds.csv", samples)
    gm.stage8_report.write_csv(dest/"prefix-summary.csv", summary)
    note = dict(
        scope="Diagnostic only. Does not grant, alter or replace G15 comparability.",
        frame="All completed draws before the indicated physics step. The in-progress draw is excluded.",
        times="All ms columns are per presented frame, including the physics component of the scene callback.",
        stats="Median of the three paired deltas. Only shown when all three complete prefixes pass.",
        shots="Cumulative at the physics boundary. Zero means no measured crew shooting in this prefix.",
        window_reason="Reports whole-window staffing and ammunition failures. G15 retains its own full set of checks.",
        logs={r["_series"]+"/"+str(Path(r["raw_path"]).with_name("battle.log")):r["_digest"] for data in (baseline, candidate or {})
              for values in data.values() for r in values},
    )
    (dest/"prefix.json").write_text(json.dumps(note, indent=1) + "\n")
    print(dest, "diagnostic prefixes", len(summary), "excluded", sum(bool(m["excluded"]) for m in summary))


if __name__ == "__main__":
    main()
