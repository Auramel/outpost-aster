"""Reconstruct stage 8's rejected run directly from its journals. No new game process."""
import csv
from itertools import accumulate
import json
from math import ceil
import os
from pathlib import Path
from statistics import median

from stage8 import scale
from stage8_report import check_front, distribution, write_csv

BASE = Path(__file__).resolve().parents[1] / ".tools/results/stage8"
ERRORS = ("ERROR:", "WARNING:", "leaked", "still in use at exit")


def tails(raw):
    stats = distribution(raw)
    n = len(raw)
    k = ceil(n / 1000)
    stats.update(slowest=k, low001=(k * 1e6 / sum(sorted(raw)[-k:])) if n >= 10000 else None)
    return stats


def read_old():
    log = BASE / "soak/soak.log"
    if (BASE / "soak/complete.json").exists() or "rounds 192 resets 192" not in (BASE / "candidate-long.log").read_text():
        raise ValueError("This reconstruction expects the rejected 192-turn run.")
    tags = ("RAW_US ", "BATTLE RESULT ", "RESTART ")
    index = 0
    prev_ms = 0
    records = []
    baseline = None
    with log.open() as stream:
        for line in stream:
            if any(error in line for error in ERRORS):
                raise ValueError(line[:240])
            if not line.startswith(tags):
                continue
            tag = tags[index % 3]
            if not line.startswith(tag):
                raise ValueError("Out-of-order frame log")
            value = json.loads(line[len(tag):])
            index += 1
            if tag == tags[0]:
                raw = value
            elif tag == tags[1]:
                result = value
            else:
                r = value
                i = len(records)
                check_front(result, 3000, bool(i % 2))
                start = r["begin_us"]
                end = r["end_us"]
                offset = r["epoch"] - r["at_ms"] / 1000
                if baseline is None:
                    baseline = offset
                if (r["turn"] != i + 1 or result["key"] != (71,83,101)[i//2%3] or
                        not prev_ms*1000 <= start < end <= (r["at_ms"]+1)*1000 or
                        len(raw) != result["frames"] or min(raw) <= 0 or sum(raw) != end-start or
                        abs(sum(raw)*1e-6-result["seconds"]) > .001 or abs(offset-baseline) > .1):
                    raise ValueError(f"Bad clock, key or interval count for turn {i+1}")
                if abs(result["seconds"] - 16) <= .2:
                    scale.validate_combat(result, True, log)
                elif i != 95:
                    raise ValueError("Unexpected clock rejection")
                prev_ms = r["at_ms"]
                records.append((r, result, raw))
    if index != 3 * 192:
        raise ValueError("Incomplete primary record")
    return records


def reconstruct(dest):
    records = read_old()
    with (BASE / "soak-rusage.csv").open() as stream:
        memory = [{k: float(v) for k,v in row.items()} for row in csv.DictReader(stream)]
    if not memory or max(b["epoch"]-a["epoch"] for a,b in zip(memory, memory[1:])) > 6:
        raise ValueError("Gaps in process memory record")
    with (BASE / "soak/rss.csv").open() as stream:
        rss = [float(r["elapsed"]) for r in csv.DictReader(stream)]
    if max(b-a for a,b in zip(rss,rss[1:])) > 3 or rss[-1] < records[-1][0]["at_ms"]/1000:
        raise ValueError("Incomplete external sampler")
    rows, hitches = [], []
    for i,(r,b,raw) in enumerate(records):
        start = r["begin_us"]
        gap = start / 1000 - (records[i-1][0]["at_ms"] if i else 0)
        origin = r["epoch"] - r["at_ms"]/1000
        epoch0 = origin + start * 1e-6
        epoch1 = origin + r["end_us"] * 1e-6
        mem = [sample for sample in memory if epoch0-gap*.001 <= sample["epoch"] <= epoch1]
        valid = not b["lost_focus"] and abs(b["seconds"]-16) <= .2
        previous_focus_loss = bool(i and records[i-1][1]["lost_focus"])
        row = dict(turn=i+1, key=b["key"], case="air" if i%2 else "ground",
                   old_eligible=valid, lost_focus=b["lost_focus"], previous_lost=previous_focus_loss,
                   gap_ms=gap, begin_epoch=epoch0, end_epoch=epoch1, seconds=b["seconds"],
                   physics_ms=b["physics_ms"], physics_p99=b["physics_p99"], tick_ms=b["tick_ms"],
                   view_total_ms=b["view_us"]*.001, scene_vram_mib=r["vram"]/2**20,
                   min_wired_mib=min(m["wired_mib"] for m in mem), max_wired_mib=max(m["wired_mib"] for m in mem),
                   min_footprint_mib=min(m["footprint_mib"] for m in mem),
                   max_footprint_mib=max(m["footprint_mib"] for m in mem), **distribution(raw))
        rows.append(row)
        for j, t in enumerate(accumulate(raw)):
            dt = raw[j]
            if dt > 50000:
                hitches.append(dict(turn=i+1, key=b["key"], old_eligible=valid, previous_lost=previous_focus_loss,
                                    frame=j+1, start_us=t-dt, end_us=t, dt_us=dt,
                                    end_epoch=epoch0+t*1e-6, prev_us=raw[j-1] if j else None,
                                    next_us=raw[j+1] if j+1<len(raw) else None))
    groups = []
    for name in ("old_eligible_air", "key83_air_without94", "all_192", "starts_after_loss", "other_eligible"):
        def select(row):
            if name == "all_192":
                return True
            if not row["old_eligible"]:
                return False
            if name == "old_eligible_air":
                return row["case"] == "air"
            if name == "key83_air_without94":
                return row["case"] == "air" and row["key"] == 83 and row["turn"] != 94
            return row["previous_lost"] == (name == "starts_after_loss")
        chosen = [r for r in rows if select(r)]
        # Mixed groups are only counts, never aggregate FPS across different scenes.
        pools = [records[r["turn"]-1][2] for r in chosen]
        summary = dict(group=name, windows=len(chosen), frames=sum(map(len, pools)),
                       over50=sum(r["over50"] for r in chosen), maximum=max(r["maximum"] for r in chosen))
        if "air" in name:
            summary.update(tails([x for raw in pools for x in raw]))
            for k in ("physics_ms","physics_p99","tick_ms","view_total_ms"):
                summary[k] = median(r[k] for r in chosen)
        groups.append(summary)
    for name, entries in (("primary",rows), ("over50",hitches), ("cohorts",groups)):
        write_csv(dest / (name+".csv"), entries)
    print("Source", BASE, "output", dest)
    print(*groups, sep="\n")


if __name__ == "__main__":
    target = Path(os.environ["OA_RESULTS_DIR"])
    target.mkdir(parents=True, exist_ok=False)
    reconstruct(target)
