"""Aggregate siege_probe.gd --swarm logs at fixed 60 Hz. No FPS inference.

python3 tests/swarm_natural.py --out .tools/tmp/swarm/summary .tools/tmp/swarm/*.log
Use e.g. A-80-723.log, B-110-723.log. Each row identifies the actual setup,
including the fixture and quotas. Captures are distinct from headless matches.
"""
import argparse
import csv
import gzip
import json
from collections import Counter, defaultdict
from pathlib import Path
from statistics import median

from siege_summary import summarize

HZ = 60
AIR = (1, 4, 5)  # Flyer, kamikaze and transporter, even after losing flight.
HIDDEN = ("frustum", "fog", "terrain", "other_solid")


def densest(points, depth):
    """Largest subset within X width 20 and Z depth (or a time span in ticks).

    Slide the left edge onto each candidate x. Within that strip a sorted
    1-D sliding window along the other axis finds the exact best rectangle.
    """
    best = []
    for edge in sorted({p[0] for p in points}):
        strip = sorted((y, x, uid) for x, y, uid in points if edge <= x <= edge + 20)
        left = 0
        for right, (y, _, _) in enumerate(strip):
            while y - strip[left][0] > depth:
                left += 1
            if right - left + 1 > len(best):
                best = strip[left:right+1]
    return best


def read(path):
    data = defaultdict(list)
    with (gzip.open(path, 'rt') if path.suffix == '.gz' else path.open()) as stream:
        for line in stream:
            if line.startswith("SIEGE "):
                _, name, value = line.split(" ", 2)
                data[name].append(json.loads(value))
            elif line.startswith(("ERROR:", "SCRIPT ERROR:")):
                raise ValueError(line.strip())
    setup, = data["setup"]
    end, = data["end"]
    samples, units, weather = data["sample"], data["unit"], data["weather"]
    ground, air = setup["cap"]
    mounts = [10, 3, 4, 4] if setup["garrison"] else [2 if setup["legacy_start"] else 6, 0, 1, 0]
    if (not setup["swarm"] or setup["hz"] != HZ or setup["stride"] != 15
            or setup["mounts"] != mounts or setup["t5"] != 2 * setup["garrison"]
            or ground != setup["requested"] or ground < 80 or air != 40):
        raise ValueError(f"invalid probe setup {setup}")
    last = end["step"]
    if ([s["t"] for s in samples] != [*range(0, last, 15), last]
            or abs(end["clock"] * HZ - last) > 1.01
            or not end["lost"] and last != setup["seconds"] * HZ):
        raise ValueError("incomplete sample stream or divergent clock")
    if len(units) != end["units"] or any(i != u["number"] or u["air"] != (u["kind"] in AIR)
                                         for i, u in enumerate(units)):
        raise ValueError("unit identity or air class mismatch")
    if sum(u["credit"] for u in units) != samples[-1]["kills"] and not end["lost"]:
        raise ValueError("kill tally diverged")
    starts = [t for t, active in weather if active]
    stops = [t for t, active in weather if not active]
    storms = list(zip(starts, stops+[last+1]))
    alive = Counter()
    changes = defaultdict(list)
    for u in units:
        if u["air"] and any(a <= u["spawn"] < b for a, b in storms):
            raise ValueError("air spawn during storm")
        changes[u["spawn"]].append((u["kind"], 1))
        if u["death"] >= 0:
            changes[u["death"]].append((u["kind"], -1))
    pending = sorted(changes, reverse=True)
    for s in samples:
        while pending and pending[-1] <= s["t"]:
            for kind, delta in changes[pending.pop()]:
                alive[kind] += delta
        kinds = s["kinds"]
        if (kinds != [alive[i] for i in range(9)]
                or sum(kinds[i] for i in AIR) != s["air"]
                or sum(kinds) != s["air"] + s["ground"]
                or not 0 <= s["air"] <= air or not 0 <= s["ground"] <= ground
                or s["goal_a"] > air or s["goal_g"] > ground
                or len(s["fire"]) != sum(mounts) + setup["t5"] or sum(s["fire"]) != sum(s["shots"])):
            raise ValueError(f"composition, quota or weapon tally diverged at {s['t']}")
        walkers = s["walkers"]
        seen = [(x, z, uid) for uid, x, z, r in walkers if r == 0]
        if (len(walkers) != s["band"] or len({w[0] for w in walkers}) != len(walkers)
                or len(seen) != s["visible"] or any(units[w[0]]["air"] for w in walkers)):
            raise ValueError(f"walker tally diverged at {s['t']}")
        s["compact"] = len(densest(seen, 12))
        s["physical"] = len(densest([(x, z, uid) for uid, x, z, _ in walkers], 12))
        for i, key in enumerate(HIDDEN, 1):
            s[key] = sum(w[3] == i for w in walkers)
    for a, b in zip(samples, samples[1:]):
        a["firing"] = sum(y > x for x, y in zip(a["fire"], b["fire"]))
    return setup, end, samples, units, weather


def window(run, start, stop):
    """SIEGE_02 left-edge integration, events in (start, stop]. No lost-time fill."""
    setup, end, samples, units, _ = run
    lo, hi = start * HZ, stop * HZ
    if end["step"] <= lo:
        return dict(window=f"{start}-{stop}", observed=0, lost=int(end["lost"]))
    row = summarize(run, start, stop)
    # SIEGE_02 percentages use the planned window. Clip them to the played part after a defeat.
    for key in ('group', 'raw'):
        row[key+'_pct'] = 100 * row[key+'_s'] / row['observed']
    ticks = [s for s in samples if lo <= s["t"] <= hi]
    segments = [(s, b["t"]-s["t"]) for s, b in zip(ticks, ticks[1:])]
    ground = [u for u in units if not u["air"]]
    contact = min((u["hit"] for u in ground if u["hit"] >= 0), default=None)

    def seconds(predicate):
        return sum(dt for s, dt in segments if predicate(s)) / HZ

    for key in ("compact", "physical"):
        best = max(ticks, key=lambda s: s[key])
        row[key+"_peak"] = best[key]
        row[key+"_at"] = best["t"]/HZ if best[key] else None
        row[key+"_s"] = seconds(lambda s: s[key] >= 5)
        row["storm_"+key+"_s"] = seconds(lambda s: s[key] >= 5 and s["storm"])
        row["clear_"+key+"_s"] = row[key+"_s"] - row["storm_"+key+"_s"]
    row["physical_only_s"] = seconds(lambda s: s["physical"] >= 5 > s["compact"])
    for key in HIDDEN:
        row[key+"_bug_s"] = sum(dt*s[key] for s, dt in segments)/HZ
    # Firing is simultaneous activity in this interval, not attribution of hits.
    row["compact_multifire_s"] = seconds(lambda s: s["compact"] >= 5 and s["firing"] >= 2)
    row["compact_guns_peak"] = max((s["firing"] for s, _ in segments if s["compact"] >= 5), default=0)
    row["aim_g_peak"] = max(s["aim_g"] for s in ticks)
    row["near_mean"] = row["near_g_mean"] + row["near_a_mean"]
    row["near_g_s"] = seconds(lambda s: s["near_g"] > 0)
    row["ground_full_s"] = seconds(lambda s: s["ground"] == setup["cap"][0])
    row["ground_goal_s"] = seconds(lambda s: s["ground"] == s["goal_g"])
    row["contact_match_g"] = contact/HZ if contact is not None and contact <= hi else None
    for field in ("visible", "aim_g"):
        row["no_"+field+"_s"] = (sum(max(0, dt-max(0, contact-s["t"])) for s, dt in segments
                                       if not s[field])/HZ if contact is not None and contact <= hi else None)
    row["first_breach"] = next((s["t"]/HZ for s in ticks if s["breaches"] > ticks[0]["breaches"]), None)
    row["spent"] = sum(row[f"shots_t{i}"] for i in range(1, 6))
    row["stock_delta"] = "/".join(str(b-a) for a, b in zip(ticks[0]["stock"], ticks[-1]["stock"]))
    deaths = [u for u in ground if lo < u["death"] <= hi]
    row["pre_band_g"] = sum(u["band"] < 0 for u in deaths)
    row["storm_death_g"] = sum(u["storm_death"] for u in deaths)
    for z in (220, 150, 77, 60, 39):
        row[f"death_above_{z}"] = sum(u["z_death"] > z for u in deaths)
    events = [(u["x_line"], u["line"], u["number"]) for u in ground
              if "x_line" in u and lo < u["line"] <= hi]
    best = densest(events, 3*HZ)
    row["cross_g"] = len(events)
    row["cross_peak"] = len(best)
    row["cross_start"] = best[0][0]/HZ if best else None
    row["cross_end"] = best[-1][0]/HZ if best else None
    row["cross_ids"] = " ".join(str(uid) for _, _, uid in best)
    return row


def events(run):
    times = ("spawn", "exit", "mid", "z220", "approach", "band", "line", "z39", "hit", "weather", "death")
    for unit in run[3]:
        row = dict(unit)
        for key in times:
            row[key] = unit[key]/HZ if unit[key] >= 0 else None
        yield row


def write(folder, name, rows):
    fields = dict.fromkeys(k for row in rows for k in row)
    with (folder / f"swarm_{name}.csv").open("w", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=fields, lineterminator="\n")
        writer.writeheader()
        for row in rows:
            writer.writerow({k: round(v, 3) if isinstance(v, float) else v for k, v in row.items()})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("logs", type=Path, nargs="+")
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    origins, climates, groups = {}, {}, defaultdict(list)
    runs, rows, units = [], [], []
    for path in sorted(args.logs):
        log = str(path.relative_to(path.parent.parent))
        try:
            run = read(path)
            setup, end, samples, _, weather = run
            seed, duration = setup["seed"], setup["seconds"]
            fixture = "garrison" if setup["garrison"] else "legacy" if setup["legacy_start"] else "normal"
            variant = path.stem.removesuffix(".log").removesuffix(f"-{seed}")
            identity = dict(variant=variant, fixture=fixture, limit_g=setup["cap"][0], limit_a=setup["cap"][1],
                            capture=int(bool(setup["capture"])))
            tags = dict(**identity, seed=seed)
            origin = [setup["fov"]] + [samples[0][key] for key in
                                       ("ground", "air", "rounds", "stock", "core", "points", "bo", "ko", "kills", "dark", "storm")]
            if origins.setdefault((fixture, seed), origin) != origin:
                raise ValueError("initial state mismatch")
            prior_end, prior_weather = climates.get(seed, (0, []))
            common_end = min(prior_end, end["step"])
            if [x for x in prior_weather if x[0] <= common_end] != [x for x in weather if x[0] <= common_end]:
                raise ValueError("storm phase mismatch")
            if end["step"] > prior_end:
                climates[seed] = end["step"], weather
            windows = [(0, min(duration, 300))]
            if duration > 510:
                windows.append((510, min(750, duration)))
            for start, stop in windows:
                stats = window(run, start, stop)
                rows.append(dict(**tags, **stats))
                groups[tuple(identity.items()), stats["window"]].append(stats)
                print(path.name, stats["window"], " ".join(
                    f"{k}={stats.get(k)}" for k in ("observed", "lost", "contact_g", "group_s", "compact_s",
                                                   "compact_peak", "compact_at", "cross_peak", "z39_g", "peak")))
            units.extend(dict(**tags, **event) for event in events(run))
            runs.append(dict(log=log, valid=1, **tags, observed=end["step"]/HZ, lost=int(end["lost"]),
                             reason=end["reason"], weather=" ".join(f"{t/HZ:.3f}{'+' if a else '-'}" for t, a in weather)))
        except (ValueError, KeyError, TypeError, IndexError, OSError) as exc:
            runs.append(dict(log=log, valid=0, reason=str(exc)))
            print(path, exc)
    medians = []
    for (identity, label), batch in groups.items():
        stats = dict(identity, window=label, runs=len(batch), defeats=sum(r["lost"] for r in batch))
        for key in dict.fromkeys(k for row in batch for k in row if k != "lost"):
            values = [row[key] for row in batch if isinstance(row.get(key), (int, float))]
            if values:
                stats[key] = median(values)
        medians.append(stats)
    write(args.out, "runs", runs)
    write(args.out, "windows", rows)
    write(args.out, "medians", medians)
    write(args.out, "units", units)
    if not all(r["valid"] for r in runs):
        raise SystemExit("Invalid runs excluded. See swarm_runs.csv.")


if __name__ == "__main__":
    main()
