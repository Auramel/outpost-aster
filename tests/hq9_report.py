"""Print one JSON row per completed HQ-9 release probe, including diagnostics."""
import json
import math
import statistics
from pathlib import Path

FOLDER = Path(__file__).resolve().parents[1] / ".tools/tmp/hq8"


def report(path):
    meta = json.loads(path.with_suffix(".json").read_text())
    extra = {}
    if path.stem.endswith(("-mixed", "-heavy")):
        field = json.loads(path.with_name(path.stem + "-field.json").read_text())
        data = field["native"]["window"]
        rows = field["native"]["frames"]
        monitors = data["monitors"]
        shots = data["shots"]
        sim = data["sim_s"]
        expected = [1500, 0] if path.stem.endswith("-heavy") else [1000, 500]
        if not data["complete"] or field["errors"] or field["issued"] != expected:
            raise ValueError(f"Incomplete or wrong roster in {path}")
        samples = [s for s in field["samples"]
                   if data["start"]["clock"] - .001 <= s["time"] <= data["end"]["clock"] + .001]
        external = meta.get("external_seconds")
        extra = dict(
            width=round(max(s["width"] for s in samples), 1),
            front=max(sum(x["front"] for x in s["sectors"]) for s in samples),
            hmg=data["hmg"], special=data["special"], service=data["service"]["working_ticks"],
            deliveries=data["service"]["deliveries"], external=external,
            clock_error_ms=round((external - data["seconds"]) * 1000, 2) if external else None,
        )
    else:
        lines = path.read_text().splitlines()
        data = next(json.loads(r.split(" ", 3)[3]) for r in lines if r.startswith("SIEGE TIMING approach"))
        rows = next(json.loads(r.split(" ", 3)[3]) for r in lines if r.startswith("SIEGE FRAMES approach"))
        monitors = data["samples"]
        shots = sum(data["per_mount"].values())
        sim = data["end"] - data["start"]
    if meta["status"] or not data["focused"] or data.get("failed"):
        raise ValueError(f"Unusable result in {path}")
    seconds = data["seconds"]
    ticks = sum(r[2] for r in rows)
    slow = sorted((r[1] for r in rows), reverse=True)[:math.ceil(len(rows) * .01)]

    def metric(key):
        values = [s[key] for s in monitors if (s.get(key) or 0) > 0]
        return round(statistics.median(values), 2) if values else None

    return dict(
        run=path.stem, fps=round(data["fps"], 2), low=round(1e6 / statistics.mean(slow), 2),
        p95=round(data["p95_ms"], 2), p99=round(data["p99_ms"], 2), worst=round(data["max_ms"], 2),
        frames=len(rows), ticks=ticks, step_frame=round(ticks / len(rows), 2),
        wall=round(seconds, 3), sim=round(sim, 3), lag=round(seconds - sim, 3),
        step_ms=round(seconds * 1000 / ticks, 3), normalized=round(seconds * 960 / ticks, 3),
        physics=metric("physics_ms"), render_cpu=metric("cpu_ms"), gpu=metric("gpu_ms"),
        peak=max(r[3] + r[4] for r in rows), shots=shots,
        rss=round(max(r[1] for r in meta["rss_mib"])), **extra,
    )


if __name__ == "__main__":
    for log in sorted(FOLDER.glob("*hq9_*.log")):
        if log.with_suffix(".json").exists() and log.stem.endswith(("-ordinary", "-h500", "-mixed", "-heavy")):
            print(json.dumps(report(log)))
