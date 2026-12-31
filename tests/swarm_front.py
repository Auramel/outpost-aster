"""Audit the usable front from full 205 s field replays, in metres.

python3 tests/swarm_front.py --before old/field-*.json --after new/field-*.json
Use the headless recordings from swarm_regression.py, not Release time slices.
"""
import argparse
from collections import Counter
import csv
import json
from math import floor
from pathlib import Path
import time

# Leave out the entrances and the final turn towards the wall. The outside
# files converge here. At Z27 defence has already removed most of the wave.
BOUNDS = {400: (-96, 104), 200: (-81, 89), 100: (-57, 65), 60: (-45, 53)}
CELL = 4


def widths(path, phase):
    data = json.loads(path.read_text())
    meta = data["meta"]
    if data["steps"] != 12300 or data["errors"] or len(data["releases"]) != meta.get("wave_size", 1500):
        raise ValueError(f"Incomplete field replay {path}")
    # Count the surface march only. Do not let a passenger's air route
    # or the ram's underground motion make a narrow column look wide.
    walkers = [a for a in data["releases"] if not a["air"] and not a["carried"] and a["kind"] != "RAM"]
    for i, z in enumerate(meta["gates_z"]):
        if z not in BOUNDS:
            continue
        xs = sorted(a["cross"][i][1] for a in walkers if len(a["cross"]) > i)
        if not xs:
            raise ValueError(f"Empty front at {z} in {path}")
        left, right = BOUNDS[z]
        bins = Counter(floor(x / CELL) for x in xs)
        # Compare the same fixed cells in both versions, using centres.
        cells = [j for j in range(left // CELL - 1, right // CELL + 1)
                 if left <= (j + .5) * CELL < right]
        n = len(xs)
        lo, hi = xs[n // 20], xs[-1 - n // 20]
        # An instantaneous view near the peak. Include all surface walkers
        # in a 24 m-deep slab in one sample, unlike the crossing histogram.
        by_step = {}
        for a in walkers:
            for tick, x_cm, z_cm, _ in a.get("trail", []):
                if abs(z_cm / 100 - z) < 12:
                    by_step.setdefault(tick, []).append(x_cm / 100)
        if not by_step:
            raise ValueError(f"No live samples around {z} in {path}")
        peak = max(by_step.values(), key=len)
        occupied = sum(bins[j] > 0 for j in cells)
        yield dict(phase=phase, case=meta["defense"], key=meta["key"], z=int(z),
                   n=n, min_x=round(xs[0],2), max_x=round(xs[-1],2), span=round(xs[-1]-xs[0],2),
                   p90_span=round(hi-lo,2), gap=round(max(b-a for a,b in zip(xs,xs[1:])),2),
                   cells_4m=occupied, available=len(cells), pct=round(100*occupied/len(cells),1),
                   busiest_pct=round(100*max(bins.values())/n,1), peak_n=len(peak),
                   peak_cells=len({floor(x/CELL) for x in peak}), peak_span=round(max(peak)-min(peak),2))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--before", type=Path, nargs="+", default=[])
    parser.add_argument("--after", type=Path, nargs="+", required=True)
    parser.add_argument("--out", type=Path, help="Name for the CSV of all route widths")
    opt = parser.parse_args()
    root = Path(__file__).resolve().parents[1] / ".tools/tmp/swarm6"
    out = opt.out or root / time.strftime("front-%Y%m%d-%H%M%S.csv")
    out.parent.mkdir(parents=True,exist_ok=True)
    rows = [r for phase, files in (("before",opt.before),("after",opt.after))
            for path in sorted(files) for r in widths(path,phase)]
    with out.open("x", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=rows[0].keys(), lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
    print(out)
    old = {(r["case"],r["key"],r["z"]):r for r in rows if r["phase"] == "before"}
    for r in rows:
        if r["phase"] != "after":
            continue
        key = r["case"], r["key"], r["z"]
        if opt.before and key not in old:
            raise RuntimeError(f"No paired record for {key}")
        # Bounds are only a target envelope. Actual hard obstacles can
        # remove cells, particularly beside the remaining near outcrop.
        if r["z"] >= 200 and (r["pct"] < 95 or r["busiest_pct"] > 8 or r["gap"] > CELL):
            raise RuntimeError(f"Column on the upper approach at {key}")
        if r["z"] == 400 and opt.before and r["peak_cells"] <= old[key]["peak_cells"]:
            raise RuntimeError(f"No improvement at peak flow at {key}")


if __name__ == "__main__":
    main()
