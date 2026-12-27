"""Audit the diagnostic release. A positive signed difference favours the server."""
import json
from statistics import median

from hq10_report import read_run, require

ORDERS = ("AB", "BA", "AC", "CA")
FLOORS = {"heavy": .584, "mixed": .784}
WALL = {"heavy": .225, "mixed": .309}


def block_values(index, counts, rows):
    require(len(counts) == 120 and min(counts) > 0, "missing support steps")
    calls = sum(counts)
    require(sum(r["calls"] for r in rows) == calls, "query count mismatch")
    result = {"block": index, "steps": len(counts), "calls": calls, "orders": {}}
    for code, (order, row) in enumerate(zip(ORDERS, rows, strict=True)):
        require(row["block"] == index and row["order"] == order, "bad ordering")
        # Independent reconstruction of the interleaving from tick totals.
        direction = 1 if index % 2 == 0 else -1
        expected = sum(n // 4 + (((code - tick - index) * direction) % 4 < n % 4)
                       for tick, n in enumerate(counts, start=index * 120))
        n = row["calls"]
        require(n == expected and n >= 100, "missing timed pairs")
        require(n >= row["hits"] >= row["accepted"] >= 0, "bad reference totals")
        require(n >= row["server_hits"] >= row["server_accepted"] >= 0, "bad B totals")
        require(row["controls"] == (n if code >= 2 else 0), "missing A/A")
        require(row["controls"] >= row["control_hits"] >= row["control_accepted"] >= 0, "bad A/A totals")
        require(min(row["a_us"], row["other_us"]) > 0, "missing timings")
        factor = calls / (n * len(counts) * 1000)
        result["orders"][order] = {
            "pairs": n, "a_us_call": row["a_us"]/n, "other_us_call": row["other_us"]/n,
            "a_ms_step": row["a_us"]*factor, "other_ms_step": row["other_us"]*factor,
            "delta_ms_step": (row["a_us"] - row["other_us"])*factor,
        }
    d = {key: values["delta_ms_step"] for key, values in result["orders"].items()}
    d["balanced"] = (d["AB"] + d["BA"]) / 2
    d["aa_balanced"] = (d["AC"] + d["CA"]) / 2
    d["first_adjusted"] = d["AB"] - d["AC"]
    d["second_adjusted"] = d["BA"] - d["CA"]
    d["adjusted"] = d["balanced"] - d["aa_balanced"]
    d["order_gap"] = d["AB"] - d["BA"]
    d["adjusted_order_gap"] = d["first_adjusted"] - d["second_adjusted"]
    result["delta_ms_step"] = d
    return result


def distribution(values):
    return {"mean": sum(values)/len(values), "median": median(values),
            "min": min(values), "max": max(values), "range": max(values)-min(values),
            "positive": sum(v > 0 for v in values), "negative": sum(v < 0 for v in values)}


def analyze(data):
    case, counts, rows = data["scene"], data["counts"], data["rows"]
    require(len(counts) == 960 and len(rows) == 32, "incomplete motion data")
    require(sum(data["kinds"].values()) == sum(counts), "kind totals")
    require(not set(data["kinds"]) - {"0", "7"}, "unexpected SandStep user")
    blocks = [block_values(i, counts[120*i:120*(i+1)], rows[4*i:4*(i+1)]) for i in range(8)]
    stats = {key: distribution([b["delta_ms_step"][key] for b in blocks])
             for key in blocks[0]["delta_ms_step"]}
    local_aa = max(abs(b["delta_ms_step"]["aa_balanced"]) for b in blocks)
    noise = max(FLOORS[case], WALL[case], local_aa)
    aa_first = max(abs(b["delta_ms_step"]["AC"]) for b in blocks)
    aa_second = max(abs(b["delta_ms_step"]["CA"]) for b in blocks)
    limits = {"AB": max(noise, aa_first), "BA": max(noise, aa_second)}
    reasons = []
    if data["errors"] or data["examples"] or max(data["max_offset_m"], data["max_point_m"], data["max_normal"]) != 0:
        reasons.append("observed mismatch")
    if data["max_offset_m"] >= .004:
        reasons.append("4 mm support error")
    for row in rows:
        if ((row["hits"], row["accepted"]) != (row["server_hits"], row["server_accepted"])
                or row["controls"] and (row["control_hits"], row["control_accepted"]) != (row["hits"], row["accepted"])):
            reasons.append("hit or acceptance mismatch")
            break
    for name in ("balanced", "adjusted", "AB", "BA", "first_adjusted", "second_adjusted"):
        if stats[name]["median"] <= limits.get(name, noise):
            reasons.append("below threshold " + name)
        if stats[name]["positive"] < 6:
            reasons.append("unstable/nonpositive " + name)
    for name in ("order_gap", "adjusted_order_gap"):
        if abs(stats[name]["median"]) > noise and max(stats[name]["positive"], stats[name]["negative"]) >= 6:
            reasons.append("order dependent " + name)
    decision = {"case": case, "eligible": not reasons, "reasons": reasons, "threshold_ms": noise,
                "release_noise_ms": FLOORS[case], "wall_noise_ms": WALL[case], "local_aa_ms": local_aa,
                "matched_order_limits_ms": limits,
                "median_ms": {name: round(row["median"], 6) for name, row in stats.items()},
                "queries": sum(counts), "controls": sum(r["controls"] for r in rows), "errors": data["errors"]}
    return {"decision": decision, "ms_per_step": stats, "blocks": blocks, "raw": data}


def audit(log, identity):
    # read_run accepts a distinct diagnostic mode. No HQ-10 fast/shadow markers.
    release = read_run(log, mode="motion", seed=71, seconds=16)
    info = json.loads(log.with_suffix(".source.json").read_text())
    require(info["identity"] == identity and info["game_result"] == "A" and info["pack"] == "HQ11-motion-shadow",
            "different diagnostic build")
    data, = [json.loads(line.split(" ", 1)[1]) for line in log.read_text().splitlines()
             if line.startswith("HQ11_MOTION ")]
    w = json.loads(log.with_name(log.stem + "-field.json").read_text())["native"]["window"]
    require(data["scene"] == release["case"] and data["key"] == 71, "wrong scenario")
    require(960 <= w["ticks"] == data["ticks"] <= 967 and data["drift"] == 0, "window or physics drift")
    require(all(w[k] == data[k] for k in ("begin_us", "end_us")), "wrong clock edges")
    require(all(w[k]["clock"] == data[k] for k in ("start", "end")), "wrong game clock")
    require(data["backend"] == "Jolt Physics" and data["max_collisions"] == 1 and data["down"]
            and not any(data[k] for k in ("recovery", "separation_ray", "exclude_bodies", "exclude_objects")),
            "server configuration")
    return {"release": release, "identity": identity, **analyze(data)}
