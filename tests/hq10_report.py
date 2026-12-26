"""Report only explicitly named, focused HQ-10 releases. Never glob HQ-9 logs."""
import argparse
from collections import Counter
import json
from pathlib import Path
import statistics

from hq9_report import report

CASES = ("ordinary", "h500", "mixed", "heavy")
METRICS = ("normalized", "fps", "low", "p95", "p99", "step_frame", "step_ms", "peak", "shots", "rss")


def require(ok, msg):
    if not ok:
        raise ValueError(msg)


def roster(field):
    """Only the physical roster of the event. Ambient units are counted separately."""
    target = [1500, 0] if field["meta"]["mode"] == "storm" else [1000, 500]
    bugs = field["releases"]
    require(not field["errors"] and not field["forbidden"], "scenario error")
    require(field["issued"] == target and len(bugs) == 1500, "partial roster")
    require(len({bug["id"] for bug in bugs}) == len(bugs), "duplicate unit")
    require(sum(bug["air"] for bug in bugs) == target[1], "wrong air count")
    for s in field["samples"]:
        require(s["plan"] == target and s["real_live"] == sum(s["living"]), "wrong accounting")
        require(all(live + lost == issued for live, lost, issued in
                    zip(s["living"], s["losses"], s["issued"], strict=True)), "unaccounted unit")


def behavior(field):
    roster(field)
    meta = field["meta"]
    releases = field["releases"]
    ground = [b for b in releases if not b["air"]]
    result = {
        "roster": dict(Counter(b["kind"] for b in releases)),
        "ambient": field["observed_background"], "lost": field["lost"], "reason": field["reason"],
        "intrusion": next((round(t - meta["contact"], 3) for t, state in field["transitions"]
                           if state["intrusion"]), None),
        "stuck": sum(bool(b["stuck"]) for b in ground),
        "losses": field["losses"],
        "losses_by_kind": dict(Counter(b["kind"] for b in releases if "death" in b)),
        "carried": sum(bool(b["carried"]) for b in ground),
        "area": sum(bool(b.get("area")) for b in releases),
    }
    for line in (100, 60):
        result[f"behind_{line}"] = sum("end" in b and b["end"][2] > line for b in ground)
    for name, group in (("ground", ground), ("walker", [b for b in ground if b["kind"] == "GROUND"
                                                         and not b["carried"]])):
        for idx, z in enumerate(meta["gates_z"]):
            if z > 100:
                continue
            times = sorted(round(b["cross"][idx][0] - meta["contact"], 3) for b in group
                           if idx < len(b["cross"]))
            mid = (len(group) - 1) // 2
            # Every release counts in the denominator, including units killed before the line.
            right = peak = 0
            for left, start in enumerate(times):
                while right < len(times) and times[right] - start < 10:
                    right += 1
                peak = max(peak, right - left)
            result[f"{name}_z{z:g}"] = dict(n=len(times), total=len(group),
                                           first=times[0] if times else None, peak10=peak,
                                           t50=times[mid] if 0 <= mid < len(times) else None)
    series = {}
    for s in field["samples"]:
        if s["step"] in range(10080, 10921, 120):
            sectors = [zone["front"] for zone in s["sectors"]]
            series[s["step"]] = dict(front=sum(sectors), sectors=sectors, width=round(s["width"], 2),
                                     n=[zone["n"] for zone in s["sectors"]], alive=s["real_live"])
    require(len(series) == 8, "missing synchronized samples")
    result["series"] = series
    result["front_mean"] = statistics.mean(s["front"] for s in series.values())
    result["width_mean"] = statistics.mean(s["width"] for s in series.values())
    return result


def read_run(log, mode="ref", seed=71, seconds=16):
    case = log.stem.rsplit("-", 1)[-1]
    require(case in CASES and log.suffix == ".log", str(log))
    text = log.read_text()
    require("ASTER BENCH release=true native=true" in text and "ASTER NATIVE SPACING" in text,
            "missing release or native proof")
    require("SCRIPT ERROR:" not in text and "ERROR:" not in text, "engine error")
    require("--profile" not in text and '"profiling":true' not in text, "profiled run")
    src = log.with_suffix(".source.json")
    info = json.loads(src.read_text())
    require(info["case"] == case and info["mode"] == mode and info["seconds"] == seconds, "mixed modes")
    expected = seed if case in ("mixed", "heavy") else 723
    require(info["seed"] == expected, "wrong seed")
    require(info.get("identity") and len(info["identity"]) >= 3, "missing binary hashes")
    row = report(log)
    row["case"] = case
    row["mode"] = mode
    if case in ("ordinary", "h500"):
        setup = next(json.loads(line.split(" ", 3)[3]) for line in text.splitlines()
                     if line.startswith("SIEGE TIMING setup "))
        start, horde = (162, 0) if case == "ordinary" else (141, 500)
        require(seconds == 16 and setup["approach"] == start and setup["horde"] == horde
                and setup["seed"] == 723 and setup["cap"] == [125, 40] and setup["contact"] == 150,
                "wrong approach")
        require(setup["driver"] == "metal" and setup["renderer"] == "forward_plus"
                and setup["quality"] == 2 and setup["scale"] == 1 and setup["hz"] == 60
                and setup["vsync"] == setup["max_fps"] == 0 and setup["time_scale"] == 1
                and setup["buffers"]["internal"] == "(3440, 1440)" and setup["buffers"]["aa"] == 6,
                "wrong approach settings")
        window = next(json.loads(line.split(" ", 3)[3]) for line in text.splitlines()
                      if line.startswith("SIEGE TIMING approach "))
        require(abs(window["start"] - start) < .15 and abs(window["end"] - start - seconds) < .15
                and abs(row["sim"] * 60 - row["ticks"]) < .1, "wrong approach interval")
    row["real_time"] = row["normalized"] <= 16.05
    row["stable60"] = row["fps"] >= 60 and row["p99"] <= 1000 / 60
    events = [json.loads(x[9:]) for x in text.splitlines() if x.startswith("HQ10 END ")]
    # Ordinary includes the separate eight-second release window before the approach.
    expected_events = (2 if case == "ordinary" else 1) if mode == "fast" else 0
    require(len(events) == expected_events, "unexpected movement instrumentation")
    if mode == "fast":
        require(events[-1]["ready"] and events[-1]["fast"] and not events[-1]["shadow"]
                and not events[-1]["native"]["profiling"] and events[-1]["counts"]["ground"] > 0,
                "candidate did not run in fast mode")
        row["movement"] = events[-1]
    if case in ("heavy", "mixed"):
        field = json.loads(log.with_name(log.stem + "-field.json").read_text())
        n = field["native"]
        w, meta = n["window"], field["meta"]
        start = 521 if case == "heavy" else 231
        require(n["planned"] == [start, start+seconds] and meta["key"] == seed, "wrong interval or seed")
        require(meta["mode"] == ("storm" if case == "heavy" else "mixed")
                and meta["defense"] == ("heavy" if case == "heavy" else "full"), "wrong scenario")
        require(n["driver"] == "metal" and n["renderer"] == "forward_plus" and meta["profile"] == 2
                and not meta["debug"] and not meta["hold"], "wrong release settings")
        for display in (n["setup"], w["display"], w["end_display"]):
            require(display["valid"] and display["internal"] == [3440, 1440] and display["scale"] == 1
                    and display["aa"] == 6 and display["hz"] == 60 and display["max_steps"] == 8
                    and display["cap"] == display["vsync"] == 0 and display["time_scale"] == 1, "wrong display")
        require(not w["focus_losses"] and w["ticks"] == row["ticks"] and abs(w["tick_error"]) < .01,
                "focus or clock lost")
        require(abs(w["start"]["clock"] - start) < .15 and abs(w["end"]["clock"] - start - seconds) < .15,
                "window did not reach its target")
        require(row["external"] and abs(row["clock_error_ms"]) < 100, "external clock mismatch")
        require("--hq10-shadow" not in meta["args"] and ("--hq10-fast" in meta["args"]) == (mode == "fast"),
                "unexpected movement flags")
        row.update(behavior=behavior(field), max_lag=w["max_lag_s"], service_detail=w["service"],
                   by_tier=w["by_tier"], fired=w["fired"], gpu_device=n["gpu"])
    return row


def summary(paths, mode, seed, seconds):
    rows = [read_run(p, mode, seed, seconds) for p in paths]
    output = {}
    identities = [json.loads(p.with_suffix(".source.json").read_text())["identity"]
                  for p in paths]
    require(all(x == identities[0] for x in identities), "binary changed between runs")
    for case in CASES:
        group = [r for r in rows if r["case"] == case]
        if not group:
            continue
        result = {key: round(statistics.median(r[key] for r in group), 3) for key in METRICS}
        result.update(count=len(group), spread=[min(r["normalized"] for r in group),
                                               max(r["normalized"] for r in group)])
        output[case] = result
    return dict(rows=rows, medians=output)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--a", type=Path, required=True, nargs="+")
    parser.add_argument("--b", type=Path, nargs="*")
    parser.add_argument("--seed", type=int, default=71)
    parser.add_argument("--seconds", type=int, choices=(16, 40), default=16)
    args = parser.parse_args()
    paths = args.a + (args.b or [])
    require(len({p.resolve() for p in paths}) == len(paths) == len({p.stem for p in paths}), "duplicate label")
    result = {"A": summary(args.a, "ref", args.seed, args.seconds)}
    if args.b:
        result["B"] = summary(args.b, "fast", args.seed, args.seconds)
        for case, b in result["B"]["medians"].items():
            a = result["A"]["medians"][case]
            b["gain_pct"] = round(100 * (1 - b["normalized"] / a["normalized"]), 2)
            b["outside_spread"] = b["spread"][1] < a["spread"][0]
    print(json.dumps(result, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
