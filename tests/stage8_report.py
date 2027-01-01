"""Summarize raw Release data, keeping profiled frames and ordinary matches separate."""
import argparse
import csv
import json
from math import ceil
from pathlib import Path
from statistics import mean, median
from stage8 import D, scale
from swarm_match import verify


def line(log, tag):
    fields = [s for s in log.splitlines() if s.startswith(tag + " ")]
    if len(fields) != 1:
        raise ValueError(f"{len(fields)} {tag} records")
    return json.loads(fields[0][len(tag)+1:])


def distribution(frames):
    if not frames or any(type(x) is not int or x <= 0 for x in frames):
        raise ValueError("Invalid frame times")
    n = len(frames)
    ms = sorted(x / 1000 for x in frames)
    tail = ceil(n / 100)
    return dict(frames=n, fps=n * 1000 / sum(ms), low=1000 / mean(ms[-tail:]),
                p50=median(ms), p95=ms[ceil(n*.95)-1], p99=ms[ceil(n*.99)-1], maximum=ms[-1],
                over33=sum(x > 33.33 for x in ms), over50=sum(x > 50 for x in ms))


def check_front(row, n, air):
    # FLYER, KAMIKAZE, TRANSPORTER, THUNDERWING, including reserved carriers.
    count = (n+1)//3 if air else 0
    a, b, c = ((count*x+50)//100 for x in (52,82,94))
    if (row["count"] != n or len(row["roster"]) != 12 or
            [row["roster"][i] for i in (1,4,5,11)] != [a,b-a,c-b,count-c]):
        raise ValueError("Wrong front or flyer composition")


def get(path):
    field = path.name.endswith("-field.json")
    folder = path.parent if field else path.parent.parent
    build, tag = folder.parent.name, folder.name
    label = path.name.split("-")[0] if field else path.parent.name
    quality, case, n, key = label.split("_")
    n, key = int(n), int(key)
    combat = case in ("air", "ground")
    result = json.loads(path.read_text())
    record = dict(build=build, tag=tag, quality=quality, case=case, n=n, key=key)
    if field:
        base = path.with_name(path.name.removesuffix("-field.json"))
        info = json.loads(base.with_suffix(".json").read_text())
        log = base.with_suffix(".log").read_text()
        w = result["native"]["window"]
        live = result["native"]["frames"]
        raw = [v[1] for v in live]
        samples = w["monitors"]
        metal = info.get("metal", {})
        role = w["swarm_us"]
        verify(base, case == "mixed", key, 16, low=quality == "low", trace=bool(metal))
        meta = result["meta"]
        expected = ("mixed","full") if case == "mixed" else ("storm","heavy")
        if (case not in ("mixed","heavy") or (meta["mode"],meta["defense"]) != expected
                or meta["debug"] or meta["hold"] or meta["wave_size"] != n or meta["seconds"] != 16
                or "ASTER BENCH release=true native=true" not in log or "ASTER NATIVE SPACING" not in log
                or sum(x[2] for x in live) != 960 or w["frames"] != len(raw)):
            raise ValueError(path)
        record.update(live0=w["start"]["active"], live1=w["end"]["active"],
                      peak=max(w["peak_active"], w["start"]["active"], w["end"]["active"]),
                      event_peak=result["peak"], shots=w["shots"], survey_ms=w["survey_s"]*1000,
                      seconds=w["seconds"], external=info["external_seconds"], steps=w["ticks"],
                      draws=mean(x["draw_calls"] for x in samples), prim=mean(x["prim"] for x in samples),
                      rss=max(x[1] for x in info["rss_mib"]), lag=w["max_lag_s"],
                      render_cpu=mean(x["cpu_ms"] or 0 for x in samples))
        if (result["errors"] or not w["focused"] or not w["complete"] or len(result["releases"]) != n
                or info["status"] or w["display"]["aa"] != (0 if quality == "low" else 6)):
            raise ValueError(path)
    else:
        log = (path.parent / ("battle.log" if combat else "scene.log")).read_text()
        raw = line(log, "RAW_US")
        samples = result["samples"]
        metal = result.get("metal", {})
        role = result.get("native_us", {})
        record.update(seconds=result["seconds"], steps=result["steps"],
                      draws=mean(x["draws"] for x in samples),
                      prim=mean(x["visible_primitives" if combat else "prim"] for x in samples))
        if combat:
            record.update(live0=samples[0]["pool"], live1=samples[-1]["pool"], peak=n,
                          kills=samples[-1]["killed"], shots=samples[-1]["shots"],
                          shadow=mean(x["shadow_primitives"] for x in samples), rss=result["peak_rss_mib"],
                          physics99=result["physics_p99"], view=result["view_us"]/len(raw)/1000)
            if not all(x["pool"] == n and x["killed"] == x["reserves"] for x in samples):
                raise ValueError(path)
        else:
            record.update(live0=n, live1=n, peak=result.get("peak", n), rss=max(x[1] for x in result["rss"]))
            if case == "march":
                if (result["mode"] != "new" or result["close"] or result["headless"]
                        or result["bodies"] or [x["step"] for x in samples] != [0,240,480,720,960]
                        or any(x["count"] != n for x in samples)):
                    raise ValueError(path)
                record.update(view=result["view_ms_per_tick"]*960/len(raw), sim=result["tick_ms"])
            else:
                record.update(setup_ms=result["load_us"]/1000, objects=samples[-1]["objects"])
                # Old packs already record the final camera transform.
                origin = result["eye"].split("O: (")[1].split(")")[0]
                empty = tuple(map(float, origin.split(","))) == (0.,25.,30.)
                if (record["peak"] or n != 0 or empty != (case == "empty")
                        or (case != "empty" and result["inside"] != (case == "inside"))):
                    raise ValueError(path)
        low = quality == "low"
        display = dict(aa=0 if low else 6, internal="(1892, 792)" if low else "(3440, 1440)",
                       upscale=int(low), viewport="(3440, 1440)")
        if (result["driver"] != "metal" or result["vsync"] or result["display"] != display
                or result.get("lost_focus", 0) or result.get("focus_losses", 0)
                or any(t in log for t in ("ERROR:", "WARNING:", "leaked", "still in use at exit"))):
            raise ValueError(path)
        if combat:
            check_front(result, n, case == "air")
            scale.validate_combat(result, low, path)
            if result["key"] != key:
                raise ValueError(path)
        elif (result["low"] != low or result["key"] != key or not result["release"]
              or result.get("cap", 0) or result.get("renderer", "forward_plus") != "forward_plus"):
            raise ValueError(path)
        if case in ("march","air","ground") and result["frames"] != len(raw):
            raise ValueError(path)
    if role:
        sim = ["abilities", "decisions", "effects", "flight", "movement", "wings", "world"]
        record.update(sim=sum(role[k] for k in sim)/960000, movement=role["movement"]/960000)
    if metal:
        if not (metal["frames"] >= 5 and metal["gpu_ms"] > 0):
            raise ValueError(path)
        record.update(gpu=metal["gpu_ms"], gpu_frames=metal["frames"])
    record.update(distribution(raw))
    if (record["steps"] != 960 or abs(sum(raw)*1e-6-record["seconds"]) > .001 or
            not (15.8 <= record["seconds"] <= 16.2 and 15.8 <= record.get("external",16) <= 16.2)
            or not (0 < record["rss"] < float("inf"))):
        raise ValueError(path)
    if "CPU_US " in log:
        timing = line(log, "CPU_US")
        if "CPU_RANGE " not in log:
            # Pilot builds only. Do not infer the span from their teardown.
            return record
        (start, count), focused = line(log, "CPU_RANGE")
        if (not focused or count-start != len(raw) or start < 0 or count*3 > len(timing)
                or len(timing) % 3 or not all(v >= 0 for v in timing)):
            raise ValueError(path)
        record["cpu"] = mean(timing[3*start:3*count:3])/1000
        record["physics"] = sum(timing[3*start+1:3*count:3])/960000
        if field:
            record["view"] = mean(timing[3*start+2:3*count:3])/1000
    return record


def write_csv(path, rows):
    with path.open("w", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=dict.fromkeys(k for r in rows for k in r), lineterminator="\n")
        writer.writeheader()
        for row in rows:
            writer.writerow({k:round(v,5) if isinstance(v,float) else v for k,v in row.items()})


def collect(labels):
    for label in labels:
        folder = D / label
        for path in sorted(list(folder.glob("*/result.json")) + list(folder.glob("*-field.json"))):
            yield get(path)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path)
    parser.add_argument("labels", nargs="+")
    args = parser.parse_args()
    rows = list(collect(args.labels))
    write_csv(args.output, rows)
    print(len(rows), "windows")
