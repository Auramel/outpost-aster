"""Per-channel Metal intervals for stage 8.1, from the existing capture export."""
from collections import defaultdict
from contextlib import contextmanager
import json
from math import ceil, isclose, isfinite
from statistics import median
import xml.etree.ElementTree as ET

import swarm_march


def union(spans):
    end = total = 0
    for start, finish in sorted(spans):
        total += max(0, finish - max(start, end))
        end = max(end, finish)
    return total


def channels(xml, pid, samples):
    """Use exactly metal_time's process, frame and depth boundaries.

    Include the schema column names and keep unknown channels separate.
    No attribution of the 'bytes' column to DRAM traffic. GPU queues and
    adjacent frames can overlap. Only the union is total GPU activity.
    """
    doc = ET.parse(xml)
    columns = [e.text for e in doc.findall(".//schema[@name='metal-gpu-intervals']/col/mnemonic")]
    fields = [columns.index(k) for k in (
        "start", "duration", "channel-name", "frame-number", "event-depth", "state", "process")]
    refs = {e.get("id"): e for e in doc.iter() if e.get("id")}
    frames = defaultdict(lambda: defaultdict(list))
    for row in doc.iter("row"):
        start, duration, name, frame, depth, state, process = (
            refs[row[i].get("ref")] if row[i].get("ref") else row[i] for i in fields)
        if (process.findtext("pid") != str(pid) or depth.text != "0"
                or state.text != "Active" or frame.tag == "sentinel"):
            continue
        t = int(start.text)
        if not name.text or t < 0 or int(duration.text) < 0:
            raise ValueError("Invalid Metal interval")
        frames[int(frame.text)][name.text].append((t, t + int(duration.text)))
    keys = sorted(frames)[1:-1]
    names = sorted({name for frame in keys for name in frames[frame]})
    if not {"Vertex", "Fragment"} <= set(names):
        raise ValueError(f"Missing Metal channels: {names}")
    rows = []
    for frame, expected in zip(keys, samples, strict=True):
        lanes = frames[frame]
        total = union(span for lane in lanes.values() for span in lane)
        if total / 1e6 != expected:
            raise ValueError(f"GPU frame {frame} differs from stage 8")
        # No Active interval attributed to this frame is missing evidence,
        # including compute reported only on the unassigned sentinel.
        # Distinguish it from an observed interval of zero duration.
        times = [union(lanes[name]) if name in lanes else None for name in names]
        excess = sum(t for t in times if t is not None) - total
        rows.append([frame, *(None if t is None else t / 1e6 for t in times), excess / 1e6])
    return {"columns": ["frame", *names, "excess_ms"], "rows": rows}


@contextmanager
def with_channels():
    # Capture.finish() imports this function just before exporting gpu.xml.
    # oa_trace still owns the capture, export, publication and cleanup.
    original = swarm_march.metal_time

    def export(folder, pid):
        result = original(folder, pid)
        path = folder / "metal.json"
        data = json.loads(path.read_text())
        data["channels"] = channels(folder/"gpu.xml", pid, data["samples"])
        path.write_text(json.dumps(data, separators=(",", ":")))
        return result

    swarm_march.metal_time = export
    try:
        yield
    finally:
        swarm_march.metal_time = original


def summarize(data):
    detail = data["channels"]
    columns, rows = detail["columns"], detail["rows"]
    if (not rows or len(rows) != data["frames"] or any(len(row) != len(columns) for row in rows)
            or len(set(columns)) != len(columns) or not {"Vertex", "Fragment"} <= set(columns)
            or [r[0] for r in rows] != sorted({r[0] for r in rows})
            or columns[0] != "frame" or columns[-1] != "excess_ms"):
        raise ValueError("Incomplete per-channel Metal record")
    for row, total in zip(rows, data["samples"], strict=True):
        observed = [value for value in row[1:-1] if value is not None]
        if (not observed or row[-1] is None or any(not isfinite(t) or t < 0 for t in [*observed, row[-1]])
                or max(observed) > total or not isclose(sum(observed) - row[-1], total, abs_tol=1e-6)):
            raise ValueError("Mismatched Metal channel union")
    result = {"gpu_p95": sorted(data["samples"])[ceil(len(rows)*.95)-1],
              "gpu_mean": data["mean_ms"], "gpu_unassigned_total": data.get("unassigned_ms"),
              "gpu_excess_ms": median(row[-1] for row in rows)}
    for stage in ("Vertex", "Fragment", "Compute"):
        key = "gpu_" + stage.lower()
        values = []
        if stage in columns:
            index = columns.index(stage)
            values = [row[index] for row in rows if row[index] is not None]
        if not values and stage != "Compute":
            raise ValueError(f"No {stage} channel samples")
        result[key] = median(values) if values else None
        result[key + "_frames"] = len(values)
    return result


def comparable(control, trial, key):
    """Report a channel delta only with observations in every frame on both sides."""
    for row in (control, trial):
        if row.get(key) is None:
            return False
        if key in ("gpu_vertex", "gpu_fragment", "gpu_compute"):
            if not row.get("gpu_frames") or row.get(key + "_frames") != row["gpu_frames"]:
                return False
    return True
