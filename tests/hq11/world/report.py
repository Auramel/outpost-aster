"""Validate recorder/playback provenance and compare paired blocks in ms/step."""
import json
from statistics import median

from run import CLIPS, DATA, require, verified

MODES = ("T11", "T10", "T01", "T00")
ORDER = ((0, 1, 3, 2), (1, 2, 0, 3), (2, 3, 1, 0), (3, 0, 2, 1))
PARTS = ("wall", "apply", "wait_process", "wait_physics", "other")


def contrasts(t):
    return {"body_with_area": t["T11"] - t["T01"],
            "body_alone": t["T10"] - t["T00"],
            "area_with_body": t["T11"] - t["T10"],
            "area_alone": t["T01"] - t["T00"],
            "combined": t["T11"] - t["T00"],
            "interaction": t["T11"] - t["T10"] - t["T01"] + t["T00"],
            "repeat_minus_T11": t["repeat"] - t["T11"]}


def spread(values):
    return {"median": median(values), "min": min(values), "max": max(values),
            "range": max(values) - min(values), "positive": sum(v > 0 for v in values),
            "negative": sum(v < 0 for v in values)}


def summarize(group, clip):
    warm = group["warm"]
    require([w["mode"] for w in warm] == list(MODES), "missing warmup")
    require(len({w["digest"] for w in warm}) == 1, "state mismatch in audit")
    require(all(w["verified_steps"] == 48 and w["ops"] == clip["ops"] for w in warm), "audit cadence")
    rows = group["rows"]
    require(len(rows) == 20, "expected four blocks and one extra T11 in each")
    blocks = []
    for index, order in enumerate(ORDER):
        sample = rows[5*index:5*index+5]
        require([r["mode"] for r in sample] == [MODES[i] for i in order] + ["T11"], "order")
        require([r["repeat"] for r in sample] == [False]*4 + [True], "repeat")
        for r in sample:
            require(r["block"] == index and r["steps"] == r["idle"] == len(r["frames_us"]) == 48, "ticks")
            require(r["state"] == clip["final"] and r["ops"] == clip["ops"], "final state or count")
            require(all(t > 0 for t in r["frames_us"]) and sum(r["frames_us"]) == r["wall_us"], "wall")
            parts = [r[p + "_us"] for p in PARTS[1:]]
            require(min(parts) >= 0 and sum(parts) == r["wall_us"], "overlapping timers")
        block = {"order": [r["mode"] for r in sample]}
        for p in PARTS:
            times = {("repeat" if r["repeat"] else r["mode"]): r[p + "_us"] / 48_000 for r in sample}
            block[p] = times | contrasts(times)
        blocks.append(block)
    stats = {part: {field: spread([b[part][field] for b in blocks]) for field in blocks[0][part]}
             for part in PARTS}
    drift = [abs(b["wall"]["repeat_minus_T11"]) for b in blocks]
    return {"actors": group["selected"], "digest": warm[0]["digest"], "blocks": blocks, "stats": stats,
            "max_abs_repeat_ms": max(drift), "median_abs_repeat_ms": median(drift)}


def provenance(folder, case, stage):
    log = (folder / f"{case}.{stage}.log").read_text(errors="replace").splitlines()
    require(not any("SCRIPT ERROR:" in line or "FAIL HQ11" in line for line in log), "engine error")
    header = json.loads(log[0])
    args = header["command"]
    require("--hq11-check" not in args and "--headless" in args and "--automated" in args, "diagnostic run")
    require(args[args.index("--fixed-fps")+1] == "60", "timebase")
    return header


def analyze(case, folder, recordings):
    source = verified(case, recordings)
    a = provenance(recordings, case, "record")
    b = provenance(folder, case, "replay")
    require(a["engine"] == b["engine"], "binary changed between recording and playback")
    raw = json.loads((folder / f"{case}.world.json").read_text())
    require(not raw["check"] and not raw["failures"] and set(raw["clips"]) == set(CLIPS), "incomplete playback")
    require(raw["hz"] == 60 and raw["scale"] == 1 and raw["engine"] == "Jolt Physics"
            and raw["render"] == "headless", "backend")
    require(raw["queries_present"] > 0 and raw["queries_absent"] > 0 and raw["rid_checks"] > 0, "no spatial probes")
    require(max(raw["max_position_m"], raw["max_basis"]) < .0005, "server transform error")
    report = {k: v for k, v in raw.items() if k != "clips"}
    report.update({"engine_sha256": a["engine"], "record_sha256": a["script"], "replay_sha256": b["script"],
                   "clips": {}})
    for name in CLIPS:
        clip, src = raw["clips"][name], source[name]
        for field in ("sha256", "stream", "static", "world", "shapes", "episode"):
            require(src[field] == clip[field], f"{case}/{name}: changed {field}")
        require(src["stats"] == clip["writes"] and src["roster"] == clip["actors"], "source roster")
        require(clip["actors"] == sum(clip["kinds"].values()), "composition")
        require(clip["world"] > 0 and clip["shapes"] > 0 and clip["writes"]["geometry"] > 0, "geometry")
        if name == "approach":
            require(clip["live"] > 200, "not a battle capture")
            if case == "mixed":
                require(clip["kinds"].get("FLYER", 0) > 0, "no airborne actors")
        elif name == "wall":
            require(clip["front"] > 0, "no front at z<27")
        elif name == "incident":
            ep = clip["episode"]
            require(ep["before"] > 0 and ep["breach"] == ep["occupied"] == 0
                    and ep["repaired"] == ep["before"], "breach or repair")
            require(ep["blast"] > 1 and clip["writes"]["deaths"] >= ep["blast"], "no area losses")
        groups = clip["groups"]
        require([g["scope"] for g in groups] == ["ground", "all"], "scope")
        require(groups[0]["selected"] == clip["kinds"]["GROUND"] and groups[1]["selected"] == clip["actors"], "selection")
        analyzed = {g["scope"]: summarize(g, clip) for g in groups}
        require(analyzed["ground"]["digest"] == analyzed["all"]["digest"], "scope disagreement")
        report["clips"][name] = {k: v for k, v in clip.items() if k != "groups"} | {"groups": analyzed}
    return report


def report(tag, source, cases):
    require(tag.isascii() and tag.isalnum() and source.isascii() and source.isalnum(), "use simple tags")
    output = {"unit": "ms/step", "cases": {case: analyze(case, DATA / tag, DATA / source) for case in cases}}
    for field in ("engine_sha256", "record_sha256", "replay_sha256", "version", "cpu"):
        require(len({r[field] for r in output["cases"].values()}) == 1, "different " + field)
    path = DATA / tag / (("world" if len(cases) > 1 else cases[0]) + ".summary.json")
    path.write_text(json.dumps(output, indent=2, ensure_ascii=False) + "\n")
    print("ms per step   T11 T10 T01 T00    body|area body|no_area area|body area|no_body combined interaction    max_abs_repeat")
    for case, data in output["cases"].items():
        for label, clip in data["clips"].items():
            for scope, group in clip["groups"].items():
                stats = group["stats"]["wall"]
                effects = [key for key in contrasts(dict.fromkeys((*MODES, "repeat"), 0)) if key != "repeat_minus_T11"]
                print(case, label, scope, group["actors"],
                      *(f"{stats[key]['median']:.3f}" for key in MODES),
                      *(f"{stats[key]['median']:+.3f}[{stats[key]['min']:+.3f},{stats[key]['max']:+.3f}]" for key in effects),
                      f"{group['max_abs_repeat_ms']:.3f}")
    print(path)
