"""Check both fronts from headless 205 s field replays. No benchmark time slices."""
import argparse
from collections import Counter
import csv
import json
from pathlib import Path
from statistics import mean, pstdev
from swarm_front import BOUNDS, CELL


def distribution(points, z):
    left, right = BOUNDS[z]
    xs = sorted(points)
    cells = {j for j in range(left // CELL - 1, right // CELL + 1)
             if left <= (j + .5) * CELL < right}
    bins = [0] * 10
    for x in xs:
        index = int(10 * (x - left) // (right - left))
        if 0 <= index < 10:
            bins[index] += 1
    n = len(xs)
    counts = Counter(int(x//CELL) for x in xs)
    density = [counts[j] for j in sorted(cells)]
    return dict(n=n, span90=round(xs[-1-n//20]-xs[n//20], 2),
                occupied=len(cells.intersection(counts)), cells=len(cells),
                cv4=round(pstdev(density)/mean(density), 3), busiest_pct=round(100*max(density)/n, 2),
                centre_pct=round(100*sum(bins[4:6])/n, 2), cv=round(pstdev(bins)/mean(bins), 3),
                outside=n-sum(bins), sectors="/".join(map(str, bins)))


def analyse(path, phase, departures):
    data = json.loads(path.read_text())
    meta = data["meta"]
    if (data["steps"] != 12300 or data["errors"] or not data["finished"] or
            data["lost"] or len(data["releases"]) != meta["wave_size"]):
        raise ValueError(path)
    schedule = meta["mode"], meta["key"]
    # "carried" can become true on a later rescue. Only the time, nest,
    # roster and type at admission belong to the immutable launch ledger.
    launch = [(a["step"], a["time"], a["origin"], a["kind"], a["air"]) for a in data["releases"]]
    if departures.setdefault(schedule, launch) != launch:
        raise ValueError(f"Different release schedule or roster at {schedule}")
    for air in (False, True):
        # Exclude riders and underground movement from the surface count.
        actors = [a for a in data["releases"] if a["air"] == air and
                  (air or not a["carried"] and a["kind"] != "RAM")]
        if not actors:
            if air and meta["mode"] != "mixed":
                continue
            raise ValueError(path)
        for i, z in enumerate(meta["gates_z"]):
            if z not in BOUNDS:
                continue
            band = {}
            for a in actors:
                for tick, x, depth, _ in a.get("trail", []):
                    if abs(depth/100-z) < 12:
                        band.setdefault(tick, []).append(x/100)
            peak = distribution(max(band.values(), key=len), z)
            total = distribution([a["cross"][i][1] for a in actors if len(a["cross"]) > i], z)
            yield dict(phase=phase, mode=schedule[0], seed=schedule[1], front="air" if air else "ground",
                       z=z, **total, **{"peak_"+k: v for k,v in peak.items()})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--before", type=Path, nargs="+", required=True)
    parser.add_argument("--after", type=Path, nargs="+", required=True)
    parser.add_argument("--out", type=Path, required=True)
    opts = parser.parse_args()
    departures = {}
    rows = [r for phase in ("before", "after") for path in sorted(getattr(opts, phase))
            for r in analyse(path, phase, departures)]
    with opts.out.open("x", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=rows[0].keys(), lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
    def keys(phase):
        return {(r["mode"],r["seed"],r["front"],r["z"]) for r in rows if r["phase"] == phase}
    if keys("before") != keys("after") or len(rows) != len(keys("after"))*2:
        raise ValueError("Unpaired replays")
    for r in rows:
        # Past Z100 the independent firing arcs, rock and entrances exclude
        # part of the floor. Keep those data, but test the unobstructed flow.
        if r["phase"] == "after" and r["z"] >= 200 and (
                r["occupied"] < .95*r["cells"] or not 14 <= r["centre_pct"] <= 26
                or r["cv"] > .30 or r["outside"] > .07*r["n"]):
            raise ValueError(r)


if __name__ == "__main__":
    main()
