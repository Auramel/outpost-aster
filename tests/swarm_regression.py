"""Replay the release fixtures at 60 physics ticks/s without timing the GPU.

python3 tests/swarm_regression.py --endurance
python3 tests/swarm_regression.py --read .tools/tmp/swarm6/run-*/field-*.json
"""
import argparse
from bisect import bisect_right
from collections import Counter
import csv
import json
from pathlib import Path
import subprocess
import time
from swarm_match import probe, roster


def execute(log, script, flags, limit):
    cmd = [probe.ENGINE, "--headless", "--path", probe.ROOT, "--fixed-fps", "60", "--quit-after", str(limit),
           "--script", "tests/" + script + ".gd", "--", "--automated", "--native-swarm", *flags]
    with log.open("x") as stream:
        status = subprocess.run(cmd, stdout=stream, stderr=subprocess.STDOUT, cwd=probe.ROOT, timeout=1800)
    text = log.read_text()
    if status.returncode or any(tag in text for tag in ("ERROR:", "WARNING:", "leaked", "FAIL", "still in use at exit")):
        raise RuntimeError(log)
    if script == "swarm_endurance" and ("ASTER ENDURANCE" not in text or "failures=0" not in text):
        raise RuntimeError(log)


def field(folder, key, mixed, size=1500):
    case = "mixed" if mixed else "heavy"
    base = folder / f"field-{case}-{key}"
    flags = ["--mode", "mixed", "--defense", "full"] if mixed else ["--mode", "storm", "--defense", "heavy", "--breach"]
    result = base.with_suffix(".json")
    execute(base.with_suffix(".log"), "horde_field",
            [*flags, "--trial-size", str(size), "--key", str(key), "--seconds", "205", "--sample", "2", "--out", str(result)], 15000)
    return result


def stalled_on_approach(actor, step):
    # A queue by the wall is different from a survivor stuck on open
    # terrain. Count unresolved waits anywhere upstream, including a
    # passenger who resumed the march after losing its carrier.
    if "death" in actor or "end" not in actor or actor["end"][2] <= 55:
        return False
    trail = actor.get("trail", [])
    cut = bisect_right(trail, step - 600, key=lambda row: row[0])
    if not cut or trail[-1][0] != step:
        return False
    x, z = trail[-1][1:3]
    return all(state in ("incoming", "front", "approach", "ram_approach") and
               (x - px)**2 + (z - pz)**2 < 100**2 for _, px, pz, state in trail[cut-1:])


def approach_queues(actors, start):
    # The field recorder reports a halt after ten seconds. Check whether
    # another ground unit was present within three metres during this
    # interval. This is a neighbourhood count, not a penetration test.
    waits = [(a, round((when - start) * 60)) for a in actors
             for when, _, _, z in a["stuck"] if z > 55]
    if not waits:
        return 0, 0
    steps = {step for a, end in waits for step, *_ in a["trail"] if end - 600 <= step <= end}
    positions = {step: {} for step in steps}
    for actor in actors:
        if actor["air"]:
            continue
        for step, x, z, state in actor.get("trail", []):
            if step in steps and state not in ("carried", "burrowing"):
                positions[step][actor["id"]] = (x, z)
    isolated = 0
    for actor, end in waits:
        if not any((x - px)**2 + (z - pz)**2 <= 300**2
                   for step, x, z, _ in actor["trail"] if end - 600 <= step <= end
                   for other, (px, pz) in positions[step].items() if other != actor["id"]):
            isolated += 1
    return len(waits), isolated


def inspect(path):
    data = json.loads(path.read_text())
    meta, actors, samples = data["meta"], data["releases"], data["samples"]
    mixed = meta["mode"] == "mixed"
    roster(path, data, mixed)
    final = samples[-1]
    flights = final["flight"]
    errors = list(data["errors"])
    if data["steps"] != 12300 or data["lost"] or not data["finished"] or data["forbidden"]:
        errors.append("incomplete")
    if any(s["real_live"] != sum(s["living"]) or s["losses_total"] != s["kills"] + s["unawarded"]
           or s["flight"]["player_dives"] > 3 or s["carried"] > s["kinds"].get("TRANSPORTER", 0) for s in samples):
        errors.append("sample ledger")
    if not any(t["alert"] and t["siren"] for _, t in data["transitions"]) or data["transitions"][-1][1]["alert"]:
        errors.append("alarm")
    if not final["switches"] or final["wrong_kind"]:
        errors.append("target selection")
    if not final["shots_hit"] or not final["hp_lost"] or not sum(data["losses"]):
        errors.append("no damage")
    if mixed:
        if flights["pickups"] < sum(r["kind"] == "TRANSPORTER" for r in actors) or not all(flights[k] for k in ("eggs", "deliveries", "falls", "needles")):
            errors.append("air abilities")
    elif not all(k in data["events"] for k in ("breach", "down", "fault")) or not final["base"]["hmg"]:
        errors.append("siege or service")
    crosses = [sum(len(r["cross"]) > n for r in actors) for n in range(6)]
    distribution = Counter(bisect_right(meta["cuts_x"], r["cross"][3][1]) for r in actors if len(r["cross"]) >= 4)
    # Defenders can kill more than half of the wave before Z60. Only
    # surviving late arrivals can be stranded. Keep a separate absolute
    # sample floor upstream and count every casualty in the report.
    lost_before = sum(len(r["cross"]) < 4 and "death" in r for r in actors)
    eligible = len(actors) - lost_before
    late = eligible - crosses[3]
    if (crosses[2] < len(actors) // 2 or crosses[3] < .97 * eligible
            or sum(size >= .05 * crosses[3] for size in distribution.values()) < 3):
        errors.append("missing routes")
    if any(not r["cross"] and "death" not in r for r in actors):
        errors.append("stuck upstream of Z400")
    stranded = [r["id"] for r in actors if stalled_on_approach(r, data["steps"])]
    if stranded:
        errors.append("unresolved approach: " + str(stranded))
    waits, isolated = approach_queues(actors, meta["start"])
    if isolated:
        errors.append("isolated approach wait")
    if any(r["air"] and r["stuck"] for r in actors):
        errors.append("aerial stall")
    if any(abs(x-14.75) < 1 and abs(z-85.77) < 1 for r in actors for _, _, x, z in r["stuck"]):
        errors.append("rock regression")
    return dict(case=meta["defense"], key=meta["key"], steps=data["steps"], peak=data["peak"],
                losses=sum(data["losses"]), hits=final["shots_hit"], damage=round(final["hp_lost"], 2),
                locks=final["locks"], switches=final["switches"], wrong_kind=final["wrong_kind"],
                inside=max(s["inside"] for s in samples), pickups=flights["pickups"], deliveries=flights["deliveries"],
                falls=flights["falls"], eggs=flights["eggs"], needles=flights["needles"],
                **dict(zip(("z400", "z200", "z100", "z60", "z27", "gate"), crosses)),
                **{f"lane{i}": distribution[i] for i in range(5)},
                died_before_z60=lost_before, live_before_z60=late,
                stranded=len(stranded), waits10s=sum(len(r["stuck"]) for r in actors),
                approach_waits=waits, isolated_waits=isolated,
                longest_s=round(max(r["longest_stop"] for r in actors), 2), errors=" / ".join(errors))


if __name__ == "__main__":
    cli = argparse.ArgumentParser()
    cli.add_argument("--keys", nargs="+", type=int, default=[71, 83])
    cli.add_argument("--size", type=int, choices=[1500,3000], default=1500)
    cli.add_argument("--endurance", action="store_true")
    cli.add_argument("--read", nargs="+", type=Path)
    opt = cli.parse_args()
    folder = probe.ROOT / (".tools/tmp/swarm7" if opt.size == 3000 else ".tools/tmp/swarm6") / time.strftime("run-%Y%m%d-%H%M%S")
    folder.mkdir(parents=True)
    print(folder, flush=True)
    files = opt.read or (field(folder, k, m, opt.size) for k in opt.keys for m in (True, False))
    rows = []
    for path in files:
        rows.append(inspect(path))
        print(rows[-1], flush=True)
    with (folder / "fields.csv").open("w", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=rows[0].keys(), lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
    if opt.endurance:
        execute(folder / "endurance.log", "swarm_endurance", ["--stage7"] if opt.size == 3000 else [], 74000)
    if any(row["errors"] for row in rows):
        raise SystemExit(1)
