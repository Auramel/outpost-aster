"""python3 tests/siege_summary.py --out .tools/tmp/siege .tools/tmp/siege/{A,B}-*.log
Read one 'variant-seed.log' per match. Include failed logs; give retries a separate variant.
Summarize --garrison matches separately from the standard opening.
"""
import argparse
import csv
import json
from collections import Counter, defaultdict
from pathlib import Path
from statistics import median


def read(path):
    data = defaultdict(list)
    for line in path.read_text().splitlines():
        if line.startswith("SIEGE ") and not line.startswith("SIEGE camera "):
            _, label, value = line.split(" ", 2)
            data[label].append(json.loads(value))
        if line.startswith(("ERROR:", "SCRIPT ERROR:")):
            data["errors"].append(line)
    setup, = data["setup"]
    end, = data["end"]
    hz = setup["hz"]
    samples = data["sample"]
    expected = list(range(0, end["step"], setup["stride"])) + [end["step"]]
    if data["errors"] or [s["t"] for s in samples] != expected or len(data["unit"]) != end["units"]:
        raise ValueError(data["errors"] or "incomplete sample or unit stream")
    if abs(end["clock"] * hz - end["step"]) > 1.01 or not end["lost"] and end["step"] != setup["seconds"] * hz:
        raise ValueError("match clock diverged")
    if max(s["air"] for s in samples) > 40 or max(s["ground"] for s in samples) > 80:
        raise ValueError("quota exceeded")
    for air,label in enumerate(("ground","air")):
        if sum(u["air"] == air and u["death"] < 0 for u in data["unit"]) != samples[-1][label]:
            raise ValueError(f"{label} tally diverged")
    if sum(u["credit"] for u in data["unit"]) != samples[-1]["kills"] and not end["lost"]:
        raise ValueError("unaccounted deaths")
    starts = [t for t, active in data["weather"] if active]
    stops = [t for t, active in data["weather"] if not active]
    for unit in data["unit"]:
        if unit["air"] and any(a <= unit["spawn"] < b for a,b in zip(starts,stops+[end["step"]+1])):
            raise ValueError("air spawn during storm")
    return setup, end, samples, data["unit"], data["weather"]


def summarize(run, start, stop):
    setup, end, samples, units, weather = run
    hz = setup["hz"]
    lo, hi = start * hz, stop * hz
    ticks = [s for s in samples if lo <= s["t"] <= hi]
    first, last = ticks[0], ticks[-1]
    row = dict(window=f"{start}-{stop}", observed=(last["t"]-lo)/hz, lost=int(last["t"] == end["step"] and end["lost"]),
               storms=" ".join(f"{t/hz:.2f}{'+' if active else '-'}" for t, active in weather if lo < t <= hi))

    def seconds(predicate):
        return sum(b["t"]-a["t"] for a,b in zip(ticks,ticks[1:]) if predicate(a))/hz

    def gap(field, threshold, contact):
        if contact is None or contact > hi:
            return None
        longest = empty = 0
        for a,b in zip(ticks,ticks[1:]):
            length = max(0,b["t"]-max(a["t"],contact))
            empty = empty+length if a[field] < threshold else 0
            longest = max(longest, empty)
        return longest/hz

    for key in ("group","raw"):
        row[key+"_s"] = seconds(lambda s: s[key] >= 3)
        row[key+"_pct"] = row[key+"_s"]*100/(stop-start)
        row[key+"_peak"] = max(s[key] for s in ticks)
    row["storm_s"] = seconds(lambda s: s["storm"])
    row["storm_group_s"] = seconds(lambda s: s["storm"] and s["group"] >= 3)
    row["dark_s"] = seconds(lambda s: s["dark"])
    contact = min((u["hit"] for u in units if not u["air"] and u["hit"] >= 0), default=None)
    row["empty_s"] = gap("visible",1,contact)
    row["band_empty_s"] = gap("band",1,contact)
    row["no_group_s"] = gap("group",3,contact)
    row["first_shot"] = end["first_shot"]/hz if lo < end["first_shot"] <= hi else None
    row["peak"] = max(s["ground"]+s["air"] for s in ticks)
    row["full_s"] = seconds(lambda s: s["ground"]+s["air"] == sum(setup["cap"]))
    row["first_full"] = next((s["t"]/hz for s in ticks if s["ground"]+s["air"] == sum(setup["cap"])),None)
    row["near_peak"] = max(s["near_g"]+s["near_a"] for s in ticks)
    for key in ("ground","air","near_g","near_a","band","visible","mouth","wall","turret","down"):
        row[key+"_peak"] = max(s[key] for s in ticks)
        row[key+"_mean"] = sum(a[key]*(b["t"]-a["t"]) for a,b in zip(ticks,ticks[1:]))/(last["t"]-lo)
    for key in ("ground","air","core","points","wall","turret","down","goal_g","goal_a"):
        row[key] = last[key]
    for key in ("kills","bo","ko","breaches"):
        row[key] = last[key]-first[key]
    for i in range(4):
        row[f"shots_t{i+1}"] = last["shots"][i]-first["shots"][i]
        row[f"rounds_t{i+1}"] = last["rounds"][i]
    # fire_salvo() records one shot per T-5, expending a shell from each of two barrels.
    row["salvos_t5"] = last["shots"][4]-first["shots"][4] if setup.get("garrison") else 0
    row["shots_t5"] = 2*row["salvos_t5"]
    row["stock"] = "/".join(map(str,last["stock"]))
    for label, air in (("g",False),("a",True)):
        group = [u for u in units if u["air"] == air]
        hits = [u["hit"] for u in group if lo < u["hit"] <= hi]
        row["contact_"+label] = min(hits)/hz if hits else None
        for name in ("spawn","band","z39","death"):
            row[name+"_"+label] = sum(lo < u[name] <= hi for u in group)
        row["pre39_"+label] = sum(lo < u["death"] <= hi and u["z39"] < 0 for u in group)
        row["credited_"+label] = sum(lo < u["death"] <= hi and u["credit"] for u in group)
        arrivals = [(u["band"]-u["spawn"])/hz for u in group if lo < u["band"] <= hi]
        row["travel_"+label] = median(arrivals) if arrivals else None
        row["post510_"+label] = sum(lo < u["band"] <= hi and u["spawn"] >= 510*hz for u in group)
    ground = [u for u in units if not u["air"]]
    late = [u for u in ground if u["spawn"] >= 510*hz]
    row["post510_150_g"] = sum(lo < u["approach"] <= hi for u in late)
    row["post510_39_g"] = sum(lo < u["z39"] <= hi for u in late)
    row["post510_first_g"] = min((u["band"]/hz for u in late if lo < u["band"] <= hi),default=None)
    launches = Counter(u["cave"] for u in ground if u["cave"] >= 0 and lo < u["spawn"] <= hi)
    packets = Counter(u["spawn"] for u in ground if lo < u["spawn"] <= hi)
    row["single_g"] = sum(size == 1 for size in packets.values())
    row["packet_g"] = max(packets.values(),default=0)
    row["caves"] = len(launches)
    row["cave_max"] = max(launches.values(),default=0)
    row["exit_g"] = sum(lo < u["exit"] <= hi for u in ground)
    row["throat_max_s"] = max(((u["exit"]-u["spawn"])/hz for u in ground if lo < u["exit"] <= hi),default=None)
    row["throat_pending_s"] = max(((last["t"]-u["spawn"])/hz for u in ground if u["spawn"] <= last["t"]
                                  and (u["exit"] < 0 or u["exit"] > hi) and (u["death"] < 0 or u["death"] > hi)),default=0.)
    return row


def write(folder, name, rows):
    if rows:
        with (folder / name).open("w",newline="") as stream:
            writer = csv.DictWriter(stream,fieldnames=rows[0].keys())
            writer.writeheader()
            for row in rows:
                writer.writerow({k:round(v,3) if isinstance(v,float) else v for k,v in row.items()})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out",type=Path,required=True)
    parser.add_argument("logs",type=Path,nargs="+")
    args = parser.parse_args()
    args.out.mkdir(parents=True,exist_ok=True)
    batches = defaultdict(list)
    conditions = {}
    runs, rows, events = [], [], []
    for path in sorted(args.logs):
        try:
            run = read(path)
            setup, end, samples, units, weather = run
            key, duration = setup["seed"], setup["seconds"]
            variant = path.stem.removesuffix(f"-{key}")
            if setup.get("garrison"):
                variant += "-garrison"
            origin = samples[0]
            initial = [setup[k] for k in ("mounts","cap","fov","hz","stride")]
            initial += [origin[k] for k in ("t","ground","air","rounds","stock","core","points","bo","ko","kills","dark","storm")]
            if conditions.setdefault("mounts",setup["mounts"]) != setup["mounts"]:
                raise ValueError("keep --garrison runs separate from normal matches")
            if conditions.setdefault(key,initial) != initial:
                raise ValueError("initial state mismatch")
            for limit in (210,300,510,720,duration):
                if limit*setup["hz"] <= end["step"]:
                    phases = [p for p in weather if p[0] <= limit*setup["hz"]]
                    if conditions.setdefault((key,limit),phases) != phases:
                        raise ValueError("storm phase mismatch")
            windows = [(0,210),(0,300),(210,300),(300,510),(510,720),(510,duration),(0,duration)]
            for start, stop in dict.fromkeys(windows):
                if start >= stop or stop > duration or start*setup["hz"] >= end["step"]:
                    continue
                stats = summarize(run,start,stop)
                rows.append(dict(variant=variant,seed=key,**stats))
                batches[variant,stats["window"]].append(stats)
            for u in units:
                item = dict(variant=variant,seed=key,air=u["air"],kind=u["kind"],cave=u["cave"],credit=u["credit"])
                for name in ("spawn","exit","mid","approach","band","z39","hit","weather","death"):
                    item[name] = u[name]/setup["hz"] if u.get(name,-1) >= 0 else None
                for name in ("x0","x_exit","x_mid","x_approach","x_band","x39"):
                    item[name] = u.get(name)
                events.append(item)
            runs.append(dict(log=path.name,complete=True,reason=end["reason"],seconds=end["step"]/setup["hz"],
                             storms=" ".join(f"{t/setup['hz']:.3f}{'+' if x else '-'}" for t,x in weather)))
        except (ValueError, KeyError, IndexError, OSError) as exc:
            runs.append(dict(log=path.name,complete=False,reason=str(exc),seconds="",storms=""))
            print(path,exc)
    for (variant,window),batch in batches.items():
        stats = {"variant":variant,"seed":"median","window":window}
        for key in batch[0]:
            if key != "window":
                values = [r[key] for r in batch if isinstance(r[key],(int,float))]
                stats[key] = median(values) if values else None
        rows.append(stats)
    write(args.out,"siege_runs.csv",runs)
    write(args.out,"siege_windows.csv",rows)
    write(args.out,"siege_units.csv",events)
    if not all(r["complete"] for r in runs):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
