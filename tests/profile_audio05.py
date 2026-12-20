"""Native M4 release runs. A = baseline, B = final, O = final with open sound paths."""
import argparse
import csv
import gzip
import hashlib
import io
import json
import math
import os
import statistics
from itertools import accumulate
from pathlib import Path

from horde_results import read, timing
from profile_r5 import cases
from swarm_perf import ROOT, NATIVE, SIZE, release_run, require, expected_units, write_rows

METER = ROOT / "tests/profile_audio05.gd"


def measure(work, name):
    variant, case = name.split("-")
    require(variant[:1] in ("A", "B", "O") and variant[1:].isdigit(), "use A1, B1, O1 etc.")
    require(case in ("ordinary", "horde", "peak"), "unknown scenario")
    prefix = work / name
    require(not prefix.with_suffix(".log").exists(), "use a fresh run ID")
    pack = work.parent / ("A.pck" if variant.startswith("A") else "B.pck")
    if case == "peak":
        script = "render_probe.gd"
        flags = [*cases["fixed"], "--placement", "--stress-count", "125"]
    else:
        script = "siege_timing.gd"
        flags = ["--ground-limit", "125", "--approach", "141" if case == "horde" else "100", "--clear"]
        if case == "horde":
            flags += ["--isolated", "--garrison", "--horde", "500", "--contact", "150"]
    flags += ["--swarm", "--seed", "723", "--audio-profile", str(METER)]
    if variant.startswith("O"):
        flags.append("--open-paths")
    print("Starting", name, flush=True)
    release_run(pack, prefix, script, ["--automated", *flags])
    run, _ = inspect(prefix)
    print(name, "foreground" if run["valid"] else "diagnostic", round(run["ms"], 3), "ms",
          round(run["fps"], 2), "FPS", run["voices"], "voices", run["paths"], flush=True)


def inspect(prefix):
    case = prefix.name.split("-")[1]
    log = prefix.with_suffix(".log")
    data = json.loads(prefix.with_suffix(".json").read_text())
    require(not data["errors"], str(data["errors"][:2]))
    require(data["probe_sha256"] == hashlib.sha256((ROOT / "tests" / data["script"]).read_bytes()).hexdigest(),
            "measurement script changed")
    result = timing(log)
    meter, = read(log, "AUDIO05 ")
    if case == "peak":
        window, = data["runs"]
        setup = window["fixture"]
        require(setup["units"] == expected_units(125) and result["peak"] == 165 and
                result["shooters"] == 24, "peak fixture incomplete")
        require(meter["spent"] == 200 and meter["reloaded"], "M-75 burst/reload incomplete")
        screen, mode = window["screen"], window["window_mode"]
        frames = list(zip(window["frame_ms"], window["tick_counts"]))
        warmup = window["warmup"]
    else:
        setup, = read(log, "SIEGE TIMING setup ")
        window, = read(log, "SIEGE TIMING approach ")
        raw, = read(log, "SIEGE FRAMES approach ")
        gap, = read(log, "SIEGE TIMING gap ")
        require(abs(gap["tick_error"]) < .01, "simulated gap drift")
        require(setup["window"] == SIZE and setup["buffers"] == window["buffers"] == NATIVE,
                "invalid window or render buffers")
        require(abs(window["start"] - setup["approach"]) < .2 and window["max_band"] > 0,
                "missing encounter or invalid start")
        if case == "horde":
            require(meter["horde"] and meter["launched"] == "(308, 92, 100)" and
                    165 < result["peak"] <= 500, "horde missing")
        else:
            require(not meter["horde"] and result["peak"] <= 165, "ordinary quota")
        screen, mode = setup["screen"], setup["mode"]
        frames = [(f[1]/1000, f[2]) for f in raw]
        warmup = 4
    require(screen == SIZE and mode in (3, 4) and setup["arch"] == "arm64" and
            setup["renderer"] == "forward_plus" and "M4" in setup["gpu"] and
            setup["audio"] == "CoreAudio" and meter["stereo"] and meter["rate"] == 48000, "hardware")
    require(setup["mounts"] == ([6, 0, 1, 0] if case == "ordinary" else [10, 4, 4, 4]) and
            setup["t5"] == (0 if case == "ordinary" else 2) and result["shooters"] > 0, "inactive garrison")
    require(meter["paths"] == prefix.name.startswith("B"), "unexpected acoustics setting")
    require(all(s["storm"] == 0 for s in window["samples"]), "unexpected storm")
    shots = sum(window["per_mount"].values())
    require(meter["counts"]["turrets"].get("requests", 0) == shots, "unexpected turret audio count")
    ticks = sum(t for _, t in frames)
    require(ticks + 1 == meter["ticks"] and len(frames) == window["frames"], "audio/frame sample count")
    require(meter["pools"]["turrets"]["limit"] == 48, "turret pool")
    if not prefix.name.startswith("A"):
        counts = meter["counts"]
        require(meter["pools"]["impact"]["limit"] == 12, "detonation pool")
        require(bool(counts["paths"]["checks"]) == meter["paths"], "unexpected obstruction checks")
        require(counts["paths"]["peak_rays"] <= 18, "acoustics budget exceeded")
        for group in ("impact", "turrets"):
            stats = counts[group]
            outcomes = ("started", "distance", "rate", "pool")
            require(stats.get("events", 0) == stats.get("requests", 0) ==
                    sum(stats.get(k, 0) for k in outcomes), "unaccounted " + group + " audio")
            require(stats.get("started", 0) == sum(counts[group + "_cues"].values()), "primary cue count")
            layers = ("pair", "mech", "wet", "case_started")
            require(stats.get("layers", 0) == sum(stats.get(k, 0) for k in layers), "secondary cue count")
        if case == "peak":
            lmg = counts["lmg"]
            require(lmg["events"] == lmg["requests"] == meter["spent"] == lmg["started"] + lmg["pool"],
                    "M-75 request count")
    dt = [ms for ms, _ in frames]
    # Separate diagnostic for early spikes after brief peak warm-up.
    # All primary results above and below retain the entire window.
    later = sorted(ms for ms, start in zip(dt, accumulate(dt, initial=0.)) if start >= 1000)
    result.update(valid=result["focus"] and result["status"] == 0 and abs(result["drift"]) < .2,
                  low_after_1s=1000/statistics.mean(later[-math.ceil(len(later)*.01):]) if later else None,
                  ms=statistics.mean(dt), median=statistics.median(dt), seconds=window["seconds"],
                  frames=len(dt), ticks=ticks, over50=sum(x > 50 for x in dt), over100=sum(x > 100 for x in dt),
                  hardware=setup, seed=window.get("seed", setup.get("seed")), mode=mode,
                  warmup=warmup, shots=shots, voices=meter["peak"], paths=meter["counts"].get("paths", {}),
                  meter=meter, samples=window["samples"], per_mount=window["per_mount"],
                  probe=data["probe_sha256"])
    return result, frames


def report(work, out):
    out.mkdir(exist_ok=True, parents=True)
    records, summary = [], []
    with gzip.GzipFile(filename=out / "frames.csv.gz", mode="wb", mtime=0) as compressed, \
            io.TextIOWrapper(compressed, newline="") as stream:
        writer = csv.writer(stream, lineterminator="\n")
        writer.writerow(["id", "frame", "ms", "ticks"])
        for path in sorted(work.glob("[ABO][1-9]*-*.json")):
            r, frames = inspect(path.with_suffix(""))
            writer.writerows((path.stem, i, ms, ticks) for i, (ms, ticks) in enumerate(frames))
            records.append(r)
            summary.append({**{k: v for k, v in r.items() if not isinstance(v, (list, dict))}, **r["paths"]})
    require(records, "no runs")
    write_rows(out / "runs.csv", summary)
    (out / "measurements.json").write_text(json.dumps(records, ensure_ascii=False, indent=1) + "\n")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("work", type=Path, help="directory under the folder holding A.pck and B.pck")
    cli.add_argument("sequence", nargs="*", help="A1-ordinary A1-horde A1-peak B1-peak O1-peak ...")
    cli.add_argument("--out", type=Path)
    opts = cli.parse_args()
    base = opts.work.resolve()
    base.mkdir(exist_ok=True, parents=True)
    os.environ["TMPDIR"] = str(base)
    for name in opts.sequence:
        measure(base, name)
    if opts.out:
        report(base, opts.out)
