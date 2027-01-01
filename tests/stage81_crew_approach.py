"""Separate full-length G15 approach fixture. Only the two initial Z origins change.

Use python3.13 -B scripts/oa_workspace.py run --task garrison81 --expect-gb 6.1 --
followed by python3.13 -B tests/stage81_crew_approach.py and one of:
  check
  calibrate --ground 76 --air 195
  baseline <calibration-run-id> [--sizes 3000 1500] [--profiles low high]
  repeat <baseline-run-id>

The pilot, baseline and repeat are distinct archives. Never pool these results
with the ordinary G15 series or reuse a pilot as a measured repetition.
"""

import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
from statistics import median

import garrison_measure as gm
import stage81_series as series

ROOT = gm.ROOT
RUNS = ROOT / ".tools/results/garrison81"
MEMBERS = ("B0", "B19")
CASES = ("ground", "air")
SIZES = (3000, 1500)
GROUND = "var z := 32. + row * 1.66 +"
FLIGHT = "z = Air.ATTACK_Z + row * speed +"
# This read-only audit runs before installation, warm-up, and both CPU edges.
# No calls to the random stream and no changes to the replacement path.
STAMP = """
func _approach81(starts: PackedVector3Array, rates: PackedFloat32Array) -> void:
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(var_to_bytes([ground.kinds, starts, goals, phases, offsets, rates,
			ground.air.approach_lanes, ground.air.cargo]))
	var valid := true
	var flying := 0
	var passengers := ground.air.cargo.size()
	var near_land := AsterTerrain.FAR_EDGE
	var far_land := 0.
	var near_air := AsterTerrain.FAR_EDGE
	var far_air := 0.
	for i in starts.size():
		var p := starts[i]
		var span := FRONTAGE.section(p.z)
		valid = valid and p.is_finite() and p.x >= span.x and p.x <= span.y and p.z < AsterTerrain.FAR_EDGE
		if ground.kinds[i] in ground.air.FLYING:
			flying += 1
			near_air = minf(near_air,p.z)
			far_air = maxf(far_air,p.z)
		elif i < starts.size() - passengers:
			near_land = minf(near_land,p.z)
			far_land = maxf(far_land,p.z)
	for i: int in ground.air.cargo:
		var j: int = ground.air.cargo[i]
		valid = valid and j >= starts.size()-passengers and starts[j] == starts[i]-Vector3.UP*1.43
	print("APPROACH81 ", JSON.stringify({"key":trial_key,"size":starts.size(),"inside":valid,
			"flying":flying,"passengers":passengers,"land_z":[near_land,far_land],
			"air_z":[near_air,far_air] if flying else [],"sha":digest.finish().hex_encode()}, "", true, true))
"""


def distances(land, air):
    if type(land) is not int or type(air) is not int or not (70 <= land <= 90 and 160 <= air <= 205):
        raise ValueError("Initial offsets must be 70–90 m on land, 160–205 m in flight")
    return [land, air]


def instrument(project, shifts):
    project = Path(project).absolute()
    battle, flight = (project / "scripts" / name for name in ("swarm_battle.gd", "swarm_air.gd"))
    if (not project.is_relative_to(ROOT / ".tools/tmp/garrison81")
            or any(p.resolve() != p for p in (project, battle, flight))):
        raise ValueError("Expected a disposable G15 project")
    land, air = distances(*shifts)
    gm.instrument(project)
    # Choose the new Z before the existing lane, terrain and approach lookups.
    # The mixed formation also uses the land origin for its ground contingent.
    old = battle.read_text()
    anchor = "\tif not native:\n\t\tif ground.posts or ground.arrival:"
    gm.inject(battle, [(GROUND, f"var z := 32. + {land}. + row * 1.66 +"),
                       (anchor, "\t_approach81(starts, rates)\n" + anchor)], STAMP)
    gm.inject(flight, [(FLIGHT, f"z = Air.ATTACK_Z + {air}. + row * speed +")])
    tail = old[old.index("func _replenish()"):]
    if tail not in battle.read_text():
        raise ValueError("Replacement path changed")


def schedule(kind, sizes, profiles):
    if kind == "calibrate":
        return [["B19", "low", c, n, 71] for n in (1500,3000) for c in CASES]
    if kind not in ("baseline", "repeat"):
        raise ValueError(kind)
    if (not sizes or not profiles or len(set(sizes)) != len(sizes) or len(set(profiles)) != len(profiles)
            or not set(sizes) <= set(SIZES) or not set(profiles) <= set(series.PROFILES)):
        raise ValueError("Invalid approach grid")
    plan = []
    for n in sizes:
        for i, key in enumerate(series.KEYS):
            for j, case in enumerate(CASES):
                for quality in profiles:
                    order = MEMBERS if (i+j+(quality == "high")) % 2 == 0 else MEMBERS[::-1]
                    plan.extend([member, quality, case, n, key] for member in order)
    return plan


def validate_stamp(stamp, spec, shifts):
    _, _, case, n, key = spec
    land, air = distances(*shifts)
    flying = (n+1)//3 if case == "air" else 0
    passengers = (94*flying+50)//100 - (82*flying+50)//100
    front = land+32
    last = front + (n-flying-passengers-1)//25 * 1.66
    near, far = stamp["land_z"]
    if (not stamp["inside"] or stamp["size"] != n or stamp["key"] != key or stamp["flying"] != flying
            or stamp["passengers"] != passengers or not re.fullmatch("[0-9a-f]{64}", stamp["sha"])
            or abs(near-front) > .381 or abs(far-last) > .381 or bool(stamp["air_z"]) != bool(flying)):
        raise ValueError(("Incorrect deployment", spec, stamp))
    if flying:
        near, far = stamp["air_z"]
        # 25 per rank. Speed-scaled spacing is the original swarm_air.place formula.
        if (abs(near-(61+air)) > .251 or not near < far < 853
                or far > 61+air+13.2*((flying-1)//25 + .25)+.001):
            raise ValueError(("Incorrect flight origin", spec, stamp))


def sample(root, relative, spec, shifts, stamps):
    source = root / relative
    member, quality, case, n, key = spec
    log = source.parent / "battle.log"
    if (source.resolve() != source or log.resolve() != log or not source.is_relative_to(root)
            or source.name != "result.json" or source.parent.parent.parent != root/member):
        raise ValueError(source)
    gm.stage8.D = root
    row = gm.sample(source, member)
    if [row[k] for k in ("build","quality","case","n","key")] != spec:
        raise ValueError("Swapped variant, profile, case, size or key")
    stamp = gm.stage8_report.line(log.read_text(), "APPROACH81")
    validate_stamp(stamp, spec, shifts)
    label = f"{case}_{n}_{key}"
    if stamp != stamps.setdefault(label, stamp):
        raise ValueError(("Placement differs", label))
    records = json.loads(source.read_text())["samples"]
    for field in ("gun_hits", "gun_kills", "shots", "killed", "reserves"):
        measured = records[-1][field] - records[0][field]
        if measured <= 0:
            raise ValueError((spec,"No measured "+field))
        row["approach_"+field] = measured
    row.update(deployment=stamp["sha"], offset_ground=shifts[0], offset_air=shifts[1] if case=="air" else 0,
               initial_ground_z=stamp["land_z"][0], initial_air_z=stamp["air_z"][0] if case=="air" else "",
               mean_z0=records[0]["mean_z"], mean_z1=records[-1]["mean_z"],
               line_peak=max(s["at_line"] for s in records))
    return row, {"path":relative, "log":gm.digest(log), "result":gm.digest(source)}


def identity():
    return dict(approach=gm.digest(Path(__file__)), **series.source_info())


def load_reference(run_id, expected):
    if not re.fullmatch("[a-f0-9]{32}", run_id):
        raise ValueError("Expected the OA run ID")
    where = RUNS / run_id
    path = where / "complete.json"
    if path.resolve() != path or not path.is_file():
        raise ValueError("Missing complete approach archive " + str(path))
    data = json.loads(path.read_text())
    plan = schedule(expected, data["sizes"], data["profiles"])
    if data["kind"] != expected or data["plan"] != plan or len(data["accepted"]) != len(plan):
        raise ValueError("Incorrect approach series")
    stamps, rows = {}, []
    for item, spec in zip(data["accepted"], plan, strict=True):
        row, check = sample(where, item["path"], spec, data["shifts"], stamps)
        if item != check:
            raise ValueError("Changed approach log")
        rows.append(row)
    if stamps != data["deployments"] or len({r["machine"] for r in rows}) != 1:
        raise ValueError("Incorrect deployment or host")
    return data, rows


def save_logs(folder, out):
    if not folder.exists():
        return
    for f in folder.rglob("*"):
        if f.is_file() and f.suffix in (".json",".log",".engine"):
            if f.resolve() != f:
                raise ValueError(f)
            copy = out / f.relative_to(folder)
            copy.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(f, copy)


def trial(work, out, spec, shifts, stamps, prior):
    member, quality, case, n, key = spec
    marker = f"{quality}_{case}_{n}_{key}"
    gm.stage8.D = work
    os.environ["ASTER_CREW"] = member
    for attempt in range(3):
        tag = f"approach81-{marker}-{attempt}"
        relative = Path(member)/tag
        folder = work / relative
        if folder.exists() or (out/relative).exists():
            raise ValueError(folder)
        gm.space(work, 6)
        try:
            gm.stage8.trial(member, tag, quality, case, n, key)
            row, entry = sample(work, str(relative / marker / "result.json"), spec, shifts, stamps)
            label = f"{case}_{n}_{key}"
            if label in prior and prior[label] != stamps[label]:
                raise ValueError(("Changed deployment",label))
            return row, entry
        except (ValueError, RuntimeError) as error:
            print("REJECTED", member, tag, str(error)[:240], flush=True)
            if attempt == 2 or not series.transient(folder):
                raise
        finally:
            # Keep all losses and failed attempts, including focus and timing failures.
            save_logs(folder, out/relative)


def costs(out, rows):
    # Copy the ordinary G15 comparability flags, including full_staff, intact.
    import csv
    table = []
    with (out/"approach-comparison.csv").open() as stream:
        for record in csv.DictReader(stream):
            if record["metric"] != "fps":
                continue
            group = [r for r in rows if (r["quality"],r["case"],str(r["n"])) ==
                     (record["quality"],record["case"],record["n"])]
            left, right = ([r for r in group if r["build"] == m] for m in MEMBERS)
            if any(tuple(r["key"] for r in side) != series.KEYS for side in (left,right)):
                raise ValueError("Unpaired inputs")
            delta = [1000/b["fps"]-1000/a["fps"] for a,b in zip(left,right,strict=True)]
            pct = [100*(a["fps"]/b["fps"]-1) for a,b in zip(left,right,strict=True)]
            row = {k:v for k,v in record.items() if k not in
                   ("metric","before","after","min0","max0","min1","max1","delta","pct","below30","frames0","frames1")}
            table.append(dict(**row, scenario="approach81", delta_ms=median(delta), pct=median(pct),
                              pct71=pct[0],pct83=pct[1],pct101=pct[2]))
    if len(table)*6 != len(rows):
        raise ValueError("Incomplete G15 comparison")
    gm.stage8_report.write_csv(out/"approach-frame-cost.csv", table)


def run(work, out, args):
    source = identity()
    prior, previous = {}, []
    if args.kind == "calibrate":
        shifts = distances(args.ground, args.air)
        sizes, profiles = [1500,3000], ["low"]
    else:
        expected = "calibrate" if args.kind == "baseline" else "baseline"
        reference, previous = load_reference(args.reference, expected)
        if args.kind == "baseline" and reference["source"] != source:
            raise ValueError("Reference export changed after calibration")
        for field in ("tool","harness","approach","driver"):
            if reference["source"][field] != source[field]:
                raise ValueError("Changed harness, driver or engine: " + field)
        prior, shifts = reference["deployments"], reference["shifts"]
        sizes = args.sizes if args.kind == "baseline" else reference["sizes"]
        profiles = args.profiles if args.kind == "baseline" else reference["profiles"]
    plan = schedule(args.kind, sizes, profiles)
    info = dict(kind=args.kind, source=source, shifts=shifts, sizes=sizes, profiles=profiles,
                reference=getattr(args,"reference",None), plan=plan,
                revision=subprocess.check_output(["git","rev-parse","HEAD"], cwd=ROOT, text=True).strip())
    out.mkdir(parents=True)
    series.write_json(out/"plan.json", info)
    print("APPROACH81", out, "offsets", shifts, "windows", len(plan), flush=True)
    pack = work/"B19/pack"
    gm.stage8.wait_for_idle()
    gm.probe.build(pack, lambda p: instrument(p,shifts), disposable=True)
    for name in ("import.log","export.log"):
        shutil.copyfile(pack/name, out/name)
    app = pack/"Measure.app"
    library = app/"Contents/Frameworks/libaster.template_release.dylib"
    subprocess.run(["codesign","--verify","--strict",library],check=True)
    binary = gm.package(app)
    if source != identity():
        raise ValueError("Source changed during export")
    series.write_json(out/"pack.json", binary)
    rows, entries, failed, stamps = [], [], [], {}
    for spec in plan:
        # A single app, moved within this lease between variants. No copies
        # of the project or the app are made by the series loop.
        target = work/spec[0]/"pack"
        if target != pack:
            if target.exists():
                raise ValueError(target)
            target.parent.mkdir(parents=True, exist_ok=True)
            pack.rename(target)
            pack = target
        try:
            row, entry = trial(work, out, spec, shifts, stamps, prior)
        except (ValueError, RuntimeError) as error:
            failed.append(dict(spec=spec, reason=str(error)))
            series.write_json(out/"rejected.json", failed)
            if args.kind != "calibrate":
                raise
            continue
        rows.append(row)
        entries.append(entry)
        series.write_json(out/"accepted.json", entries)
        print("APPROACH", *spec, "staff", row["staff0"], row["staff1"], "losses", row["losses"],
              "crew shots", row["last_shots"], "gun hits/kills", row["approach_gun_hits"], row["approach_gun_kills"],
              "steps",row["steps"],"seconds",round(row["seconds"],4),flush=True)
    if failed or len(rows) != len(plan):
        raise ValueError("Incomplete calibration. See rejected.json and retained logs.")
    if binary != gm.package(pack/"Measure.app") or source != identity():
        raise ValueError("Binary, scene or harness changed during measurement")
    if len({r["machine"] for r in rows+previous}) != 1:
        raise ValueError("Host changed")
    if args.kind == "repeat" and stamps != prior:
        raise ValueError("Missing or altered starts during replay")
    # Replay the archived files through the same checks before marking complete.
    check_stamps = {}
    for spec, entry in zip(plan, entries, strict=True):
        _, replay = sample(out, entry["path"], spec, shifts, check_stamps)
        if replay != entry:
            raise ValueError("Incomplete archive")
    if check_stamps != stamps:
        raise ValueError("Archive starts differ")
    gm.compare(out, rows, "approach")
    if args.kind != "calibrate":
        costs(out, rows)
    series.write_json(out/"complete.json", dict(**info, package=binary, deployments=stamps, accepted=entries))
    print("Completed separate approach scenario", out, flush=True)


def check(work):
    # Exercise exact G15 injection anchors without exporting, launching or
    # recursively copying any project directory.
    for land, air in ((70,160), (76,195), (90,205)):
        project = work / f"case-{land}"
        (project/"scripts").mkdir(parents=True)
        for f in ("game", "supply", "swarm_battle", "swarm_march", "swarm_runtime", "swarm_air"):
            rel = "scripts/" + f + ".gd"
            shutil.copyfile(ROOT/rel, project/rel)
        shutil.copyfile(ROOT/"tests/horde_field.gd", project/"horde_field.gd")
        (project/"drive.gd").write_text("extends Node\nfunc _ready() -> void:\n\tvar driver: Node\n")
        instrument(project, [land,air])
        body = (project/"scripts/swarm_battle.gd").read_text()
        flight = (project/"scripts/swarm_air.gd").read_text()
        before = (ROOT/"scripts/swarm_battle.gd").read_text()
        if (f"32. + {land}. + row" not in body or f"ATTACK_Z + {air}. + row" not in flight
                or body.count("_approach81(starts, rates)") != 1
                or before[before.index("func _replenish()"):before.index("func admit(")] not in body):
            raise ValueError("Shifted a non-initial wave")
        for spec in schedule("baseline", SIZES, series.PROFILES):
            _, _, kind, n, seed = spec
            flying = (n+1)//3 if kind == "air" else 0
            cargo = flying*12//100
            stamp = dict(inside=True,size=n,key=seed,flying=flying,passengers=cargo,sha="1"*64,
                         land_z=[land+32, land+32+(n-flying-cargo-1)//25*1.66],
                         air_z=[air+61,air+61+(flying//25-1)*13.2] if flying else [])
            validate_stamp(stamp, spec, [land,air])
            try:
                validate_stamp(dict(stamp,inside=False), spec, [land,air])
            except ValueError:
                pass
            else:
                raise ValueError("Out-of-range placement accepted")
    print("Approach static check passed. Pilot 4 windows, Low/3000 baseline 12, full grid 48.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="kind", required=True)
    commands.add_parser("check")
    pilot = commands.add_parser("calibrate")
    pilot.add_argument("--ground", type=int, default=76)
    pilot.add_argument("--air", type=int, default=195)
    first = commands.add_parser("baseline")
    first.add_argument("reference")
    first.add_argument("--sizes", nargs="+", type=int, choices=SIZES, default=[3000])
    first.add_argument("--profiles", nargs="+", choices=series.PROFILES, default=["low"])
    commands.add_parser("repeat").add_argument("reference")
    args = parser.parse_args()
    task = os.environ.get("OA_RUN_ID")
    if not task:
        parser.error("Use oa_workspace.py run --task garrison81")
    work = Path(os.environ["OA_TASK_DIR"])
    dest = Path(os.environ["OA_RESULTS_DIR"])
    if (work.resolve() != ROOT / ".tools/tmp/garrison81"/("run-"+task) or dest.resolve() != RUNS/task):
        parser.error("Unexpected task path")
    if args.kind == "check":
        check(work)
    else:
        with gm.measurement_slot(("build",)):
            run(work, dest, args)


if __name__ == "__main__":
    main()
