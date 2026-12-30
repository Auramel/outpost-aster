#!/usr/bin/env python3
"""Summarize real simulation logs separately from frame pacing in a macOS Release."""
import argparse
import json
import math
import statistics
from bisect import bisect_left
from pathlib import Path

from swarm_perf import NATIVE, SIZE, release_run, require


def read(path, tag):
    with path.open() as stream:
        return [json.loads(line[len(tag):]) for line in stream if line.startswith(tag)]


def siege(path):
    setup, = read(path, "SIEGE setup ")
    end, = read(path, "SIEGE end ")
    samples = read(path, "SIEGE sample ")
    units = read(path, "SIEGE unit ")
    hz = setup["hz"]
    require(len(units) == end["units"] and setup["swarm"] and hz == 60, "incomplete match")
    ground = [u for u in units if not u["air"]]
    times = sorted(u["line"] for u in ground if "x_line" in u)
    seen = max(samples, key=lambda row: row["visible"])
    points = [p for p in seen["walkers"] if p[3] == 0]
    require(len(points) == seen["visible"] and sum(end["mix"]) == end["peak"], "inconsistent counts")
    spans = [max(p[i] for p in points) - min(p[i] for p in points) if points else 0 for i in [1,2]]
    last = samples[-1]
    require(last["t"] == end["step"], "incomplete samples")
    crossings = [max((bisect_left(times, t+seconds*hz)-i for i,t in enumerate(times)), default=0) for seconds in (3,10)]
    spend = last["shots"].copy()
    if len(spend) == 5:
        spend[4] *= setup.get("t5_rounds_per_shot", 2)
    contacts = [u["wall"] / hz for u in ground if u["wall"] >= 0]
    return dict(name=path.stem, mounts=setup["mounts"], peak=end["peak"], mix=end["mix"], event=end["horde"],
                visible=len(points), at=seen["t"]/hz, spans=spans, z60=crossings, z39=sum(u["z39"]>=0 for u in ground),
                contacts=len(contacts), first=min(contacts, default=None), breaches=last["breaches"], repairs=end["wall_repair"],
                work=end["work_seconds"], shots=spend, kills=last["kills"], bo=last["bo"],
                lost=end["lost"], seconds=end["clock"])


def timing(path):
    data = json.loads(path.with_suffix(".json").read_text())
    require(not data["errors"], str(data["errors"][:2]))
    strike = read(path, "SIEGE STRIKE ")
    if data["runs"]:
        row, = data["runs"]
        setup = row["fixture"]
        require(row["gpu_buffers"] == NATIVE and row["display"] == SIZE and row["vsync"] == row["max_fps"] == 0, "display")
        frame_ms = row["frame_ms"]
        frames = row["frames"]
        peak = max(row["samples"], key=lambda sample: sample["active"])
        population = peak["active"]
        drift = row["seconds"] - row["ticks"]/60
    else:
        setup, = read(path,"SIEGE TIMING setup ")
        row, = read(path,"SIEGE TIMING approach ")
        raw, = read(path,"SIEGE FRAMES approach ")
        require(setup["buffers"] == row["buffers"] == NATIVE and setup["vsync"] == setup["max_fps"] == 0, "display")
        frame_ms = [frame[1]/1000 for frame in raw]
        frames = len(raw)
        population = max(frame[3]+frame[4] for frame in raw)
        peak = max(row["samples"], key=lambda sample: sample["active"])
        drift = row["seconds"] - (row["end"]-row["start"])
        for hit in strike:
            i = bisect_left([frame[0] for frame in raw], round(hit["at"]*1000))
            require(0 < i < frames, "impact outside frame history")
            hit["impact_ms"] = frame_ms[i]
            hit["next_ms"] = frame_ms[i+1:i+4]
            hit["net_bo"] = hit["bo"] - hit["cost"]
    require(all(sum(s["units"]) == s["active"] for s in row["samples"]), "population accounting")
    require(setup["quality"] == 2 and setup["time_scale"] == 1 and setup["hz"] == 60 and setup["driver"] == "metal", "graphics")
    require(frames == row["frames"] and abs(sum(frame_ms)/1000 - row["seconds"]) < .001, "frame accounting")
    ordered = sorted(frame_ms)
    mounts = row["per_mount"]
    return dict(name=path.stem, gpu=setup["gpu"], focus=row["focused"], status=data["status"], drift=drift,
                peak=population, sampled_peak=peak["active"], sampled_mix=peak["units"],
                shooters=sum(v > 0 for v in mounts.values()), mounts=len(mounts),
                fps=frames/row["seconds"], low=1000/statistics.mean(ordered[-math.ceil(frames*.01):]),
                p95=ordered[math.ceil(frames*.95)-1], p99=ordered[math.ceil(frames*.99)-1], worst=ordered[-1],
                rss=max(r[1] for r in data["rss_mib"]), video=max(s["renderer_mib"] for s in row["samples"]),
                physics=statistics.median(s["physics_ms"] for s in row["samples"]),
                cpu=statistics.median(s.get("cpu_ms",s.get("view_cpu")) for s in row["samples"]),
                gpu_ms=statistics.median(s.get("gpu_ms",s.get("view_gpu")) for s in row["samples"]) or None,
                strike=strike)


def run(options):
    path = options.out.resolve()
    path.parent.mkdir(parents=True, exist_ok=True)
    require(not path.with_suffix(".log").exists() and options.pack.is_file(), "new output and existing PCK required")
    if options.case.startswith("peak"):
        from profile_r5 import cases
        script = "render_probe.gd"
        flags = cases["fixed"] + ["--placement","--stress-count","125"]
        if options.case == "peak23":
            flags.append("--legacy-garrison")
        elif options.case == "peak24":
            flags.append("--peak24")
    else:
        script = "siege_timing.gd"
        flags = ["--ground-limit","125","--approach",str(options.approach),"--clear"]
        if options.case != "ordinary":
            flags += ["--horde",str(options.limit),"--isolated"]
        if options.case == "strike":
            flags.append("--orbital")
        if options.case == "garrison":
            flags.append("--garrison")
    release_run(options.pack.resolve(), path, script, ["--automated",*flags,"--swarm","--seed",str(options.seed)])
    result = timing(path.with_suffix(".log"))
    print(json.dumps(result))
    require(result["status"] == 0 and result["focus"] and abs(result["drift"]) < .2, "invalid real-time window")
    if options.case.startswith("peak"):
        require(result["peak"] == 165 and result["shooters"] == result["mounts"] == int(options.case[4:]),
                "incomplete artificial peak")
    else:
        require(result["peak"] <= (165 if options.case == "ordinary" else options.limit), "over quota")
        require(result["mounts"] == (30 if options.case == "garrison" else 7), "wrong garrison")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    commands = cli.add_subparsers(dest="command", required=True)
    bench = commands.add_parser("run")
    bench.add_argument("case", choices=["peak23","peak24","peak30","ordinary","start","garrison","strike"])
    bench.add_argument("pack", type=Path)
    bench.add_argument("out", type=Path)
    bench.add_argument("--limit", type=int, default=500, choices=range(165,501), metavar="165..500")
    bench.add_argument("--approach", type=int, default=141)
    bench.add_argument("--seed", type=int, default=723)
    for key in ["siege","timing"]:
        commands.add_parser(key).add_argument("files", nargs="+", type=Path)
    options = cli.parse_args()
    if options.command == "run":
        run(options)
    else:
        for path in options.files:
            print(json.dumps((siege if options.command == "siege" else timing)(path)))
