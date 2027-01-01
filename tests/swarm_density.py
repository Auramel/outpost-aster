"""Reproduce the headless density probe on the real combat scene.

    python3 tests/swarm_density.py
    python3 tests/swarm_density.py --cases ramp gate west east mixed steady --steps 3600
    python3 tests/swarm_density.py --stress
    python3 tests/swarm_density.py --cases orbital recover --steps 3600
    python3 tests/swarm_density.py --cases caves --steps 10800 --period 60
    python3 tests/swarm_density.py --read before-natural before-breach --report-only

The clock is fixed at 60 Hz. Timings are CPU observations, never Release FPS.
Rows in the trace contain generation handles, metres, and the actual capsule
for the current pose. A pair counts once per snapshot. Distances use finite
3D segments, independent of the C++ narrow phase.
"""
import argparse
from collections import Counter, defaultdict, namedtuple
import json
from math import floor, hypot, sqrt
import os
from pathlib import Path
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / ".tools/tmp/swarm4/density"
GODOT = ROOT / ".tools/Godot.app/Contents/MacOS/Godot"
NATURAL = ["--ground-horde", "--ground-natural"]
CASES = {"natural": NATURAL, "steady": ["--ground-horde"], "breach": ["--ground-breach"],
         "mixed": ["--air-mixed"], "west": NATURAL, "east": NATURAL, "gate": NATURAL,
         "switchback": NATURAL, "ramp": NATURAL, "frontage": NATURAL, "recover": NATURAL, "outcrops": NATURAL, "caves": NATURAL, "orbital": [], "unblock": NATURAL}
Row = namedtuple("Row", "id kind x y z radius length rise offset ax az state stage wall target category melee gx gz entry priority",
                 defaults=[0, 0])
Body = namedtuple("Body", "row x y z half")
SLOP = .001  # safe_margin, metres
HALO = .80   # report nearest free gaps up to 80 cm; larger gaps are censored


def capsule(r):
    return Body(r, r.x + r.ax * r.offset, r.y + r.rise, r.z + r.az * r.offset,
                max(0., .5 * r.length - r.radius))


def tip_distance(x, z, b):
    dx, dz = x - b.x, z - b.z
    u = min(b.half, max(-b.half, dx * b.row.ax + dz * b.row.az))
    return (dx - u * b.row.ax) ** 2 + (dz - u * b.row.az) ** 2


def horizontal(a, b):
    # Both segments lie parallel to the XZ plane. Their projections either
    # cross or one of the four endpoints realises the minimum separation.
    ax, az = a.row.ax, a.row.az
    bx, bz = b.row.ax, b.row.az
    det = ax * bz - az * bx
    dx, dz = b.x - a.x, b.z - a.z
    if abs(det) > 1e-10 and abs(dx * bz - dz * bx) <= abs(det) * a.half and abs(dx * az - dz * ax) <= abs(det) * b.half:
        return 0.
    return min(tip_distance(a.x + ax * a.half, a.z + az * a.half, b),
               tip_distance(a.x - ax * a.half, a.z - az * a.half, b),
               tip_distance(b.x + bx * b.half, b.z + bz * b.half, a),
               tip_distance(b.x - bx * b.half, b.z - bz * b.half, a))


def clearance(a, b):
    dy = abs(a.y - b.y)
    if a.row.offset and b.row.offset:
        lateral = horizontal(a, b)
    elif a.row.offset or b.row.offset:
        if a.row.offset:
            a, b = b, a
        dy = max(0., dy - a.half)
        lateral = tip_distance(a.x, a.z, b)
    else:
        dy = max(0., dy - a.half - b.half)
        lateral = (a.x - b.x) ** 2 + (a.z - b.z) ** 2
    return sqrt(lateral + dy * dy) - a.row.radius - b.row.radius


def neighbours(rows):
    cells = defaultdict(list)
    for r in rows.values():
        a = capsule(r)
        reach = r.radius + (a.half if r.offset else 0.) + HALO * .5
        x0, x1 = floor((a.x - reach) / 2), floor((a.x + reach) / 2)
        z0, z1 = floor((a.z - reach) / 2), floor((a.z + reach) / 2)
        for x in range(x0, x1 + 1):
            for z in range(z0, z1 + 1):
                cell = cells[x, z]
                for bx, bz, b in cell:
                    if x != max(x0, bx) or z != max(z0, bz):
                        continue
                    d = clearance(a, b)
                    if d <= HALO:
                        yield r, b.row, d
                cell.append((x0, z0, a))


def analyse(trace, outwork=0):
    occupied, fields, phases, kinds, headings, targets = (Counter() for _ in range(6))
    halts, pairs, stale, previous, last_target = {}, {}, {}, {}, {}
    longest = {}
    stuck = {}
    worst_target = {}
    clearances = {}
    entries = defaultdict(set)
    passed = set()
    joined = set()
    waiting = {}
    worst_rail = {}
    worst_queue = {}
    departures = {}
    worst = {}
    changes = 0
    priority_checks, wrong_priority = 0, []
    markers = {z: {} for z in (400, 200, 100, 60, 25.5, 15.62, 12, 6)}
    tunnel, blocked_exit = {}, {}
    longest_exit = {}
    exit_start, last_depth, longest_search = {}, {}, {}
    emerged = missing = 0
    exposed = {}
    open_stop = {}
    line_waiting, longest_line = {}, {}
    records = []
    halfway, pinned = {}, []
    attackers, through = {}, set()
    entered, breached, approached = set(), set(), set()
    gallery = set()
    prior = 0
    for line in trace.open():
        tick, outer, inner, core, raw, *extra = json.loads(line)
        rows = {r[0]: Row(*r) for r in raw}
        buried, flying, carried, total = extra or [[], 0, 0, len(rows)]
        if len(rows) + len(buried) + flying + carried != total:
            raise ValueError(f"{trace} population mismatch at {tick}")
        tunnel = {i: tunnel.get(i, tick) for i, x, z in buried}
        blocked_exit = {i: blocked_exit.get(i, tick) for i, x, z in buried if z <= 26.55}
        # A ram can leave the line to seek a free seat farther from
        # the wall. Keep its generation on the clock until it surfaces.
        # Between sparse snapshots a change to increasing Z also proves
        # arrival: only a ram that reached the line may double back.
        for i, x, z in buried:
            if z <= 26.55 or z > last_depth.get(i, z):
                exit_start.setdefault(i, tick)
        last_depth = {i: z for i, x, z in buried}
        for i, first in list(exit_start.items()):
            # A generation lost between samples is not a confirmed exit.
            surfaced = i in rows
            if i not in tunnel:
                del exit_start[i]
                if not surfaced:
                    missing += 1
                    continue
                emerged += 1
            delay = (tick - first) / 60
            if delay > longest_search.get("seconds", -1):
                longest_search = dict(id=i, first=first, tick=tick, seconds=delay, surfaced=surfaced)
        for i, first in blocked_exit.items():
            delay = (tick - first) / 60
            if delay > longest_exit.get("seconds", 0):
                longest_exit = dict(id=i, seconds=delay, tick=tick)
        if len(raw) != len(rows) or tick <= prior:
            raise ValueError(f"{trace} invalid generation handles or clock")
        if tick == 120:
            halfway = {r.id: (r.x, r.y, r.z) for r in rows.values()}
        if tick == 247:
            pinned = [r.id for r in rows.values() if r.z > 55 and halfway.get(r.id) == (r.x, r.y, r.z)]
        duration = tick - prior
        bins = Counter((floor(r.x / 8), floor(r.z / 8)) for r in rows.values())
        groups = Counter((floor(r.x), floor(r.z)) for r in rows.values())
        close, stops, old, alone = {}, {}, {}, {}
        affected = set()
        ahead = {}
        deep = 0
        gaps = dict.fromkeys(rows, HALO)
        for a, b, gap in neighbours(rows):
            pair = "/".join(map(str, sorted((a.kind, b.kind))))
            clearances[pair] = min(clearances.get(pair, HALO), gap)
            gaps[a.id] = min(gaps[a.id], gap)
            gaps[b.id] = min(gaps[b.id], gap)
            if gap < .05:
                for r, other in ((a, b), (b, a)):
                    # A neighbour on the side or behind is not a queue.
                    # Advance only the test capsule one short stride towards
                    # the actual waypoint. Require an impending 3D overlap.
                    dx, dz = r.gx - r.x, r.gz - r.z
                    distance = hypot(dx, dz)
                    if distance < .20 or (other.x-r.x)*dx + (other.z-r.z)*dz <= 0:
                        continue
                    pose = capsule(r)
                    step = pose._replace(x=pose.x + .10*dx/distance, z=pose.z + .10*dz/distance)
                    if clearance(step, capsule(other)) < -SLOP:
                        ahead[r.id] = other.id
            if gap >= -SLOP:
                continue
            depth = -gap
            key = tuple(sorted((a.id, b.id)))
            close[key] = pairs.get(key, tick)
            held = tick - close[key]
            if held > longest.get("ticks", -1):
                longest = dict(ticks=held, ids=key, tick=tick, at=[a.x, a.z], states=[a.state, b.state])
            if depth > worst.get("depth", 0):
                worst = dict(depth=depth, tick=tick, at=[a.x, a.z], ids=key, states=[a.state, b.state])
            if depth > .1:
                deep += 1
            phases["/".join(sorted((a.state, b.state)))] += 1
            kinds[pair] += 1
            affected.update(key)
        queued, blocked, unresolved = {}, {}, {}
        for r in rows.values():
            start = departures.setdefault(r.id, r.z)
            if start - r.z > 26:
                passed.add(r.id)
            if r.z <= 55:
                joined.add(r.id)
            if r.entry:
                entries[r.kind].add(r.id)
            if r.target:
                targets[r.category] += 1
                changes += int(r.id in last_target and last_target[r.id] != r.target)
                last_target[r.id] = r.target
                if r.category < 0:
                    key = (r.id, r.target)
                    old[key] = stale.get(key, tick)
                    if tick - old[key] > worst_target.get("ticks", -1):
                        worst_target = dict(ticks=tick - old[key], id=r.id, target=r.target, state=r.state, step=tick)
            if outwork and tick <= 420 and r.target == outwork and r.melee:
                attackers.setdefault(r.id, r.x)
            if outwork and tick >= 420 and r.z < 24 and 14 < r.x < 27:
                through.add(r.id)
            if r.stage in (4, 6):
                entered.add(r.id)
            if not outer and not inner and r.stage == 4 and abs(r.x) < 3 and 0 < r.z < 6 and r.y > 3:
                gallery.add(r.id)
            if r.stage == 3:
                breached.add(r.id)
            if r.wall >= 0 and r.id not in approached:
                fields[r.wall] += 1
                approached.add(r.id)
            p = previous.get(r.id)
            if r.priority and r.target and (not p or r.target != p.target):
                priority_checks += 1
                if r.target != r.priority:
                    wrong_priority.append(dict(id=r.id, step=tick, selected=r.target, expected=r.priority))
            if not p:
                continue
            for z, crossings in markers.items():
                if p.z > z >= r.z and r.id not in crossings:
                    crossings[r.id] = (tick, floor(r.x / 4))
            dx, dz = r.x - p.x, r.z - p.z
            speed = hypot(dx, dz) * 60 / duration
            if speed > .25:
                headings["left" if dx < -abs(dz) else "right" if dx > abs(dz) else "in" if dz < 0 else "out"] += 1
            if (r.melee or p.melee or r.state != p.state or r.state not in
                    ("incoming", "front", "cross", "approach", "return_to_transit", "inside", "ram_approach")
                    or speed >= .1 or hypot(r.gx - r.x, r.gz - r.z) < .20):
                continue
            if gaps[r.id] < .05:
                queued[r.id] = waiting.get(r.id, prior)
                delay = (tick - queued[r.id]) / 60
                if delay > worst_queue.get("seconds", 0):
                    worst_queue = dict(seconds=delay, state=r.state, id=r.id, kind=r.kind, at=[r.x, r.z], tick=tick)
            stops[r.id] = halts.get(r.id, prior)
            seconds = (tick - stops[r.id]) / 60
            area = "open" if r.state in ("incoming", "front") and r.z > 55 else "contact"
            if seconds > stuck.get(area, {}).get("seconds", 0):
                stuck[area] = dict(seconds=seconds, id=r.id, kind=r.kind, state=r.state, at=[r.x, r.z], tick=tick)
            # A ram can clear the low arch but still wedge its tail
            # against the last rail while turning towards the core.
            if (r.state == "ram_approach" and abs(r.x) < 1.8 and -1.5 < r.z < .5
                    and r.id not in ahead and seconds > worst_rail.get("seconds", 0)):
                worst_rail = dict(seconds=seconds, id=r.id, at=[r.x, r.z], tick=tick)
            if area == "open" and seconds >= 2.:
                unresolved[r.id] = dict(seconds=seconds, blocker=ahead.get(r.id), at=[r.x, r.z])
            if area == "open" and r.id in ahead:
                blocked[r.id] = line_waiting.get(r.id, prior)
                delay = (tick - blocked[r.id]) / 60
                if delay > longest_line.get("seconds", 0):
                    longest_line = dict(seconds=delay, id=r.id, blocker=ahead[r.id], at=[r.x, r.z], tick=tick)
            if area == "open" and r.id not in ahead:
                alone[r.id] = exposed.get(r.id, prior)
                delay = (tick - alone[r.id]) / 60
                if delay > open_stop.get("seconds", 0):
                    open_stop = dict(seconds=delay, id=r.id, kind=r.kind, at=[r.x, r.z], tick=tick)
        exposed, line_waiting = alone, blocked
        nearest = sorted(gaps.values()) or [HALO]
        peak = max(bins.values(), default=0)
        occupied.update(bins)
        records.append(dict(step=tick, count=len(rows), peak8=peak, peak1=max(groups.values(), default=0),
                            underground=len(tunnel), blocked_exits=len(blocked_exit), pending_exits=len(exit_start),
                            flying=flying, carried=carried,
                            free_stops=sum(tick - t >= 120 for t in alone.values()),
                            open_stops=len(unresolved), open_queues=sum(tick - t >= 120 for t in blocked.values()),
                            occupied8=len(bins), pairs=len(close), depth10=deep, affected=len(affected),
                            waits=sum(tick - t >= 120 for t in stops.values()), stale=len(old),
                            queues=sum(tick - t >= 120 for t in queued.values()),
                            min_gap=nearest[0], p10_gap=nearest[len(nearest) // 10], median_gap=nearest[len(nearest) // 2],
                            advanced26=len(passed), at55=len(joined), inside=len(entered), cross=len(breached), gallery=len(gallery),
                            outer=outer, inner=inner, core=core))
        previous, pairs, halts, stale, waiting, prior = rows, close, stops, old, queued, tick
    profiles = {z: dict(count=len(crossings), lanes=Counter(lane for tick, lane in crossings.values()),
                        first=min((tick for tick, lane in crossings.values()), default=None),
                        last=max((tick for tick, lane in crossings.values()), default=None))
                for z, crossings in markers.items()}
    # Keep the three original groups separate. A later arrival from a
    # cave must not conceal a failed early landing at the same marker.
    recoveries = {}
    if trace.stem.endswith("-recover"):
        for z, upper in ((60, 110), (200, 300), (400, 550)):
            group = {i for i, start in departures.items() if z < start < upper}
            recoveries[z] = dict(started=len(group), passed=len(group.intersection(markers[z])),
                                 missing=sorted(group.difference(markers[z])))
    return dict(records=records, recoveries=recoveries, orbital_pins=pinned, attackers=attackers, through=len(through), max_depth=worst, longest=longest, slow=stuck, free_stop=open_stop,
                unresolved=unresolved, rail_stop=worst_rail, open_queue=longest_line, tunnel_wait=longest_exit, crossings=profiles, gate_checks=priority_checks, gate_errors=wrong_priority,
                tunnel_exit=dict(pending=len(exit_start), surfaced=emerged, missing=missing, longest=longest_search),
                phases=phases, by_kind=kinds, headings=headings, wall_choices=fields, closest_by_kind=clearances,
                stale_target=worst_target, queue=worst_queue, passed_waypoint={k:len(v) for k,v in entries.items()},
                target_classes=targets, target_changes=changes, occupied8=len(occupied))


def run(case, limit, period, label, size=1500):
    path = OUT / f"{label}-{case}"
    log = path.with_suffix(".log")
    trace = path.with_suffix(".jsonl")
    env = dict(os.environ, ASTER_DENSITY_CASE=case, ASTER_DENSITY_STEPS=str(limit),
               ASTER_DENSITY_PERIOD=str(period), ASTER_DENSITY_FILE=str(trace))
    with log.open("w") as out:
        p = subprocess.run([GODOT, "--headless", "--fixed-fps", "60", "--path", ROOT,
                            "--log-file", path.with_suffix(".godot.log"), "--script", "res://tests/swarm_density.gd",
                            "--", "--automated", "--swarm-battle", "--battle-measure", "--trial-size", str(size), *CASES[case]],
                           env=env, cwd=ROOT, timeout=max(180, limit * .18),
                           stdout=out, stderr=subprocess.STDOUT)
    if p.returncode:
        raise RuntimeError(f"{p.returncode} {log}")
    return path


def report(path, size=1500):
    log = path.with_suffix(".log")
    text = log.read_text()
    if text.count("DENSITY RESULT ") != 1 or any(x in text for x in
            ("ERROR", "WARNING:", "BATTLE FAILED", "Leaked instance:", "still in use at exit", "CrashHandlerException")):
        raise RuntimeError(log)
    row = json.loads(text.split("DENSITY RESULT ")[1].splitlines()[0])
    row.update(analyse(path.with_suffix(".jsonl"), row.get("outwork", 0)))
    failures = []
    end_step = row["step"]
    if sum(row["roster"]) != {"west":360, "east":360, "gate":120, "switchback":11, "ramp":3, "frontage":48, "recover":9, "outcrops":16, "caves":300, "orbital":1000}.get(row["scenario"], size):
        failures.append("wrong roster")
    if row["native_us"]["steps"] != end_step - 60 and not row["lost"]:
        failures.append("wrong native step count")
    if row["scenario"] == "steady" and row["pool"] != size:
        failures.append("replenishment")
    if row["stale_target"].get("ticks", 0) > 60:
        failures.append("stale target")
    if row["gate_errors"]:
        failures.append("ram target priority")
    if row["max_depth"].get("depth", 0.) > SLOP:
        failures.append("capsule overlap")
    # Report every halt. A short wait behind another capsule is allowed
    # only if the column subsequently moves. Keep the existing two-second
    # unresolved criterion and catch even resolved jams of ten seconds.
    if row["unresolved"]:
        failures.append("unresolved approach stall")
    if row["free_stop"].get("seconds", 0) >= 2.:
        failures.append("unobstructed approach stall")
    if row["slow"].get("open", {}).get("seconds", 0) >= 10.:
        failures.append("prolonged approach stall")
    end = row["records"][-1]
    if row["samples"] != len(row["records"]) or end["step"] != row["step"]:
        raise RuntimeError(f"Incomplete snapshots {log}")
    # Engineers can repair a gate after the column passes. Require an
    # actual climb in the central gallery while both pairs are destroyed.
    if row["scenario"] == "gate" and end_step >= 1020 and not end["gallery"]:
        failures.append("blocked open gate")
    if row["scenario"] == "unblock":
        if end_step < 1200 or not row["queued"] or row["surfaced"] != row["queued"] or row["last_exit"] > 2100:
            failures.append("mine clearance did not release buried rams")
    if row["scenario"] == "orbital" and row["orbital_pins"]:
        failures.append("stationary before orbital impact")
    # Five leaders were able to attack the core while every following
    # pair remained wedged at the inner gate for the rest of the run.
    if row["scenario"] == "orbital" and (row["lost"] or end_step >= 3600):
        if end["inside"] <= 5 or end["core"] >= row["records"][0]["core"]:
            failures.append("column stalled after the first orbital survivors")
    if row["scenario"] == "frontage" and end_step >= 1020:
        lanes = row["attackers"].values()
        if len(lanes) < 3 or max(lanes) - min(lanes) < 2. or not row["through"]:
            failures.append("frontage or newly opened section")
    # A breach alone is not a successful attack. The low flanks can
    # become a dead end against the terrace after the wall is broken.
    # Check that the line can turn, reach the ramp and damage the core.
    penetration = {"caves": 10800, "frontage": 3600, "steady": 7200}
    if row["scenario"] in penetration and (row["lost"] or end_step >= penetration[row["scenario"]]):
        if not end["inside"] or end["core"] >= row["records"][0]["core"]:
            failures.append("open route did not lead to core damage")
    if row["scenario"] == "recover":
        if end_step >= 1020 and row["recoveries"][60]["passed"] < 3:
            failures.append("early landing or rock notch")
        if end_step >= 3600 and (row["recoveries"][400]["passed"] < 3 or row["recoveries"][200]["passed"] < 3):
            failures.append("western route pocket")
    if row["scenario"] == "outcrops" and end_step >= 3600 and end["advanced26"] < sum(row["roster"]):
        failures.append("blocked rock approach")
    if row["scenario"] == "switchback" and end_step >= 1020 and row["crossings"][100]["count"] < 11:
        failures.append("blocked western rock turn")
    if row["scenario"] == "ramp" and end_step >= 1020:
        if not row["gate_checks"] or end["outer"] or end["inner"] or row["crossings"][6]["count"] != sum(row["roster"]):
            failures.append("ram and escorts blocked at ramp")
    if row["rail_stop"].get("seconds", 0) >= 2.:
        failures.append("ram stuck at upper rail")
    if row["scenario"] == "east" and (row["lost"] or end_step >= 3600) and not end["outer"] and not end["inner"]:
        if not row["crossings"][6]["count"]:
            failures.append("open eastern ramp stalled below the arch")
    if row["scenario"] == "breach" and end_step >= 1020 and (end["outer"] or not end["cross"]):
        failures.append("no breach")
    if row["scenario"] in ("natural", "breach", "mixed", "steady") and end_step >= 1020:
        if len(row["wall_choices"]) < 3 or not row["target_classes"] or not row["target_changes"]:
            failures.append("routes or retargeting")
    if row["scenario"] == "caves" and end_step >= 3600 and end["advanced26"] < sum(row["roster"]):
        failures.append("blocked cave")
    if row["scenario"] == "caves" and (end_step >= 10800 or row["lost"]):
        if row["crossings"][400]["count"] < sum(row["roster"]) or len(row["crossings"][200]["lanes"]) < 4:
            failures.append("blocked long approach")
    row["failures"] = failures
    path.with_suffix(".json").write_text(json.dumps(row, indent=2) + "\n")
    print(path.name, end, "longest", row["longest"], "stalls", row["slow"],
          "states", row["phases"].most_common(4), "targets", row["target_classes"],
          "kinds", row["by_kind"].most_common(6), "failures", failures, flush=True)
    return row


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cases", choices=CASES, nargs="+")
    global OUT
    parser.add_argument("--size", type=int, choices=range(10,3001,10), metavar="N", default=1500)
    parser.add_argument("--steps", type=int)
    parser.add_argument("--stress", action="store_true", help="Run long approaches, both flanks, gates and full-size waves")
    parser.add_argument("--period", type=int, default=30)
    parser.add_argument("--read", nargs="+", help="Analyse previously captured traces")
    parser.add_argument("--report-only", action="store_true")
    args = parser.parse_args()
    if args.size != 1500:
        OUT = ROOT / ".tools/tmp/swarm7" / f"density{args.size}"
    OUT.mkdir(parents=True, exist_ok=True)
    label = time.strftime("%Y%m%d-%H%M%S") + f"-{os.getpid()}"
    cases = args.cases or (CASES if args.stress else ["natural", "breach"])
    def limit(case):
        if args.steps is not None:
            return args.steps
        if not args.stress:
            return 1020
        return {"unblock": 2100, "switchback": 1020, "ramp": 1020, "caves": 14400, "steady": 7200}.get(case, 3600)
    paths = [OUT / Path(name).name for name in args.read] if args.read else (
        run(case, limit(case), args.period, label, args.size) for case in cases)
    failures = {}
    for path in paths:
        row = report(path, args.size)
        if row["failures"]:
            failures[path.name] = row["failures"]
    if failures and not args.report_only:
        raise RuntimeError(failures)


if __name__ == "__main__":
    main()
