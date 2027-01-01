"""Matched graphical Release measurements, one Mac and one series at a time.
python3.13 -B tests/garrison_measure.py SERIES build --reference .tools/tmp/garrison/A
python3.13 -B tests/garrison_measure.py SERIES smoke core idle field limits
Use --quality low for the inherited Apple M1 controlled combat profile.
"""
import argparse
from contextlib import contextmanager
import hashlib
import inspect
import json
import math
import os
from pathlib import Path
import statistics
import shutil
import subprocess
import sys
import time
import stage8
import stage8_report
from stage8 import probe
from swarm_match import inputs

ROOT = probe.ROOT
BASE = ROOT / ".tools/tmp/garrison"
# oa_trace requires the result under the executing project's .tools/tmp.
REFERENCE = ROOT.parent/"A" if ROOT.parts[-4:] == (".tools", "tmp", "garrison", "B") else BASE/"A"
VARIANTS = ("A", "B0", "B19")
STAFF = {"A": 0, "B0": 0, "B15": 15, "B19": 19, "Bsim": 19}
AMMO = "THRESHER STINGER DRAGONFLY BULBA DREADNOUGHT RIFLE SNIPER LAUNCHER LMG SHOTGUN".split()
FLOW = "opening arrived returned player crew mounts".split()
STEPS = (0, 240, 480, 720, 960)

# Instrument BOTH exported copies at the actual stock mutations. Preserve
# A's own withdrawal logic and cross-check B's production journal separately.
LEDGER = """
var probe_flows: Array[PackedInt64Array] = []
var probe_deliveries := []
var probe_sim: Node

func _probe_reset() -> void:
	probe_flows.clear()
	probe_deliveries.clear()
	for i in 6:
		var counters := PackedInt64Array()
		counters.resize(Ammo.size())
		probe_flows.append(counters)
	for k in Ammo.size():
		probe_flows[0][k] = _stock[k]
"""

# The release driver already observes physics after the game and swarm.
# Snapshot only five instants, defer all logging until after the last draw.
METER = """
var _crew_game: Node
var _crew_sim: Node
var _crew_staff: Node
var _crew_fixture := {}
var _crew_history := []
var _crew_live := false
var _crew_paused := 0
var _crew_origin := 0

func crew_prepare(scene: Node) -> void:
	_crew_game = scene
	_crew_sim = scene.assault.battle_trial
	scene.warehouse.probe_sim = _crew_sim
	_crew_staff = __STAFF__
	_crew_fixture = _crew_read()

func _crew_read() -> Dictionary:
	var store: AsterSupply = _crew_game.warehouse
	var stock := []
	var reserved := []
	var carried := []
	var shots := []
	for i in AsterSupply.Ammo.size():
		stock.append(store.stock(i))
		reserved.append(store.reserved(i))
		carried.append(0)
		shots.append(0)
	var ledger := []
	for amounts in store.probe_flows:
		ledger.append(Array(amounts))
	var staff := _crew_staff
	var bodies := 0
	var views := 0
	if staff:
		shots = Array(staff.combat.shots)
		for person: Dictionary in staff.roster:
			if person.is_empty():
				continue
			bodies += int(is_instance_valid(person.body) and person.body.alive)
			views += int(is_instance_valid(person.view))
			if person.kind >= 0:
				carried[person.kind] += person.reserve + person.magazine
	var mounts := []
	for gun in _crew_game.player.emplacements:
		mounts.append(gun.rounds + gun.reserve + gun._pending)
	return {"step":_crew_sim.step, "engine":Engine.get_physics_frames(), "paused":_crew_paused,
		"frame":frames.size() / 3, "hz":Engine.physics_ticks_per_second, "scale":Engine.time_scale,
		"active":_crew_sim.pending, "match":_crew_game.assault.native_match == _crew_sim,
		"storm":_crew_game.daylight.storm_active(), "lost":_crew_game.lost,
		"count":staff.active if staff else 0, "running":staff._running if staff else false,
		"visual":staff._visual if staff else false, "views":views, "bodies":bodies,
		"clock":staff.clock if staff else 0., "losses":staff.losses if staff else 0,
		"arrivals":staff.arrivals if staff else 0, "empty":staff.unarmed_seconds if staff else 0.,
		"personal":staff.shots if staff else 0, "repairs":staff.combat.repairs if staff else 0,
		"stock":stock, "reserved":reserved, "flows":ledger, "journal_ok":__JOURNAL__,
		"shipments":store.probe_deliveries.duplicate(), "shots":shots, "carried":carried, "guns":mounts}

func _crew_edge() -> void:
	_crew_live = edges.size() == 1
	if _crew_live:
		_crew_origin = _crew_sim.step
	_crew_history.append(_crew_read())
"""
SUMMARY = """
	print("CREW_MEASURE ", JSON.stringify({"variant":OS.get_environment("ASTER_CREW"),
		"cpu":OS.get_processor_name(), "ammo":AsterSupply.Ammo.keys(),
		"fixture":_crew_fixture, "samples":_crew_history}, "", true, true))
"""


def inject(path, edits, extra=""):
    text = path.read_text()
    for before, after in edits:
        if text.count(before) != 1:
            raise ValueError(f"Expected one {before!r} in {path}")
        text = text.replace(before, after)
    path.write_text(text + extra)


def pin_b19(project):
    """Keep the original Stage 8.1 cohorts in the disposable benchmark scene."""
    if project.resolve() == ROOT:
        raise ValueError("Expected a private benchmark fixture")
    anchor = 'var crew := "--garrison" in options'
    inject(project / "scripts/game.gd", [(anchor, "balance.garrison_size = 19\n\tbalance.command_income_percent = 0\n\t" + anchor)])


def instrument(project):
    stage8.instrument(project)
    game = project / "scripts/game.gd"
    integrated = "var garrison: Node3D" in game.read_text()
    if integrated != (probe.ROOT == ROOT):
        raise ValueError("Reference must predate integration and candidate must include the director")
    if integrated:
        pin_b19(project)
        line = 'var crew := "--garrison" in options'
        inject(game, [(line, '''var mode := OS.get_environment("ASTER_CREW")
	if mode in ["B19", "B15", "Bsim"]:
		options.append("--garrison-15" if mode == "B15" else "--garrison")
		if mode == "Bsim":
			options.append("--garrison-sim")
	else:
		options.append("--no-garrison")
	''' + line)])
    owner = "(4 if crew else 3)" if integrated else "3"
    returns = "_stock[kind] += accepted" if integrated else "_stock[kind] += clampi(quantity, 0, free_space(kind))"
    init = "_stock = balance.supply_capacity.duplicate()"
    reset = "_stock[kind] = capacity(kind)"
    take = "_stock[kind] -= quantity"
    arrival = "_stock[shipment.kind] += shipment.quantity"
    inject(project / "scripts/supply.gd", [
        (init, init + "\n\t_probe_reset()"),
        (reset, reset + "\n\t_probe_reset()"),
        (take, take + f"\n\tprobe_flows[5 if kind < Ammo.RIFLE else {owner}][kind] += quantity"),
        (returns, "var previous := _stock[kind]\n\t" + returns + "\n\tprobe_flows[2][kind] += _stock[kind] - previous"),
        (arrival, arrival + """
		probe_flows[1][shipment.kind] += shipment.quantity
		# Warehouse runs before the swarm increments its step. The field
		# driver pauses for 30 draws before warmup, so engine ticks drift.
		var delivery_step := int(probe_sim.step) + 1 if is_instance_valid(probe_sim) else 0
		probe_deliveries.append([delivery_step, shipment.kind, shipment.quantity])"""),
    ], LEDGER)

    # In the field, capturing the setup before set_test_base or the placement
    # of the heavy perimeter would include a reset in the measured ledger.
    for name, anchor in (("scripts/swarm_battle.gd", 'print("BATTLE READY "'),
                         ("horde_field.gd", "started = Time.get_ticks_usec()"),
                         ("stage8_idle.gd", "for i in 150:")):
        path = project / name
        if path.read_text().count(".meter.cpu_edge()") != 2:
            raise ValueError(f"Missing stage 8 boundaries in {path}")
        inject(path, [("\t" + anchor, "\tget_tree().root.get_child(0).meter.crew_prepare(game)\n\t" + anchor)])
    meter = METER.replace("__STAFF__", "scene.garrison" if integrated else "null")
    meter = meter.replace("__JOURNAL__", "store.probe_flows == store.flows" if integrated else "true")
    focus = "focused = focused and get_window().has_focus()"
    start = "func _tick_start() -> void:"
    end = "func _exit_tree() -> void:"
    inject(project / "stage8_meter.gd", [
        (focus, focus + "\n\t_crew_edge()"),
        (start, start + "\n\tif _crew_live and get_tree().paused:\n\t\t_crew_paused += 1"),
        ("\t\tphysics_begin = 0\n", """		physics_begin = 0
	if _crew_live and _crew_history.size() < 4 and _crew_sim.step - _crew_origin == 240 * _crew_history.size():
		_crew_history.append(_crew_read())
"""),
        (end, end + SUMMARY),
    ], meter)


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


@contextmanager
def source_root(root):
    # Both swarm_match.inputs and stage8.instrument read release_probe.ROOT.
    previous = probe.ROOT
    probe.ROOT = root
    try:
        yield
    finally:
        probe.ROOT = previous


def fingerprint(root):
    lib = root / "native/bin/libaster.template_release.dylib"
    # inputs() includes imported resources, scenes and gameplay scripts.
    extra = {name: digest(root/"tests"/name) for name in ("stage8_meter.gd", "stage8_idle.gd")}
    with source_root(root):
        return [inputs(), digest(lib), extra]


def harness():
    names = ("garrison_measure", "stage8", "stage8_report", "swarm_scale", "swarm_battle",
             "swarm_march", "swarm_match", "release_probe", "oa_trace")
    return {name: digest(ROOT/"tests"/(name+".py")) for name in names}


def package(app):
    exe, = (app/"Contents/MacOS").iterdir()
    pck, = app.rglob("*.pck")
    lib = app/"Contents/Frameworks/libaster.template_release.dylib"
    return dict(binary=digest(exe), pck=digest(pck), native=digest(lib))


def space(folder, gib):
    free = shutil.disk_usage(folder).free / (1 << 30)
    if free < gib:
        raise RuntimeError(f"Only {free:.1f} GiB available. Paused before starting a new run (need {gib} GiB)")


def build(d, control):
    if control == ROOT or not (control/"project.godot").exists():
        raise ValueError("Expected a distinct pre-integration game")
    meta = dict(control=str(control), engine=probe.ENGINE, tool=digest(Path(probe.ENGINE)),
                harness=harness(), sources={}, packs={})
    for key, root in (("A", control), ("B0", ROOT)):
        space(d, 9)
        art = d/key/"pack"
        meta["sources"][key] = fingerprint(root)
        with source_root(root):
            # Older isolated snapshots predate the optional temporary
            # export tree. The signed app is all this driver needs.
            if "disposable" in inspect.signature(probe.build).parameters:
                probe.build(art, instrument, disposable=True)
            else:
                probe.build(art, instrument)
        if fingerprint(root) != meta["sources"][key]:
            raise ValueError(f"{root} changed during export")
        app = art/"Measure.app"
        lib = app/"Contents/Frameworks/libaster.template_release.dylib"
        subprocess.run(["codesign", "--verify", "--strict", lib], check=True)
        meta["packs"][key] = package(app)
    for name in ("B15", "B19", "Bsim"):
        # The field fixture enforces a workspace five parents above the
        # executable. Symlinks resolve to B0 and break the output path.
        space(d, 6)
        pack = d/name/"pack"
        pack.mkdir(parents=True)
        subprocess.run(["cp", "-cR", d/"B0/pack/Measure.app", pack], check=True)
    (d/"inputs.json").write_text(json.dumps(meta, indent=2))


def verify_export(d):
    meta = json.loads((d/"inputs.json").read_text())
    if (meta["engine"] != probe.ENGINE or digest(Path(probe.ENGINE)) != meta["tool"]
            or harness() != meta["harness"] or fingerprint(Path(meta["control"])) != meta["sources"]["A"]
            or fingerprint(ROOT) != meta["sources"]["B0"]):
        raise ValueError("Source, driver or engine changed since export. Start a new series")
    for variant in STAFF:
        app = d/variant/"pack/Measure.app"
        if app.resolve() != app or package(app) != meta["packs"]["A" if variant == "A" else "B0"]:
            raise ValueError(f"Wrong executable, pack or native library in {app}")


def cases(group):
    if group == "smoke":
        yield "low", "air", 500, 71, ("A", "B0", "B15", "Bsim", "B19")
        return
    if group == "limits":
        for n in (1000,2250,2300):
            for q in ("low","high"):
                yield q, "air" if n==1000 else "heavy", n, 71, VARIANTS
        return
    if group == "metal":
        for c in ("ground","air","heavy","inside"):
            for q in ("low","high"):
                yield q,c,0 if c=="inside" else 3000,71,("B0","B19")
        return
    names, sizes = {
        "core": (("ground","air"), (1500,3000)),
        "field": (("mixed","heavy"), (1500,3000)),
        "idle": (("open","inside"), (0,)),
        "small": (("ground","air"),(500,)),
    }[group]
    for key in (71,83,101):
        for c in names:
            for n in sizes:
                for q in ("low","high"):
                    yield q,c,n,key,VARIANTS


def diff(after, before):
    return [a-b for a, b in zip(after, before, strict=True)]


def validate_state(s, size, visual, match):
    if (s["hz"] != 60 or s["scale"] != 1 or s["lost"] or s["match"] != match or s["active"] < 0
            or s["running"] != bool(size) or s["visual"] != visual or s["count"] != s["bodies"]
            or s["views"] != (s["count"] if visual else 0) or not 0 <= s["count"] <= size
            or s["count"] + s["losses"] - s["arrivals"] != size):
        raise ValueError(f"Incorrect mode, population or clock at step {s['step']}")
    if not s["journal_ok"] or len(s["flows"]) != len(FLOW):
        raise ValueError("Warehouse ledger mismatch")
    for vector in [s["stock"], s["reserved"], s["shots"], s["carried"], *s["flows"]]:
        if len(vector) != len(AMMO) or any(type(x) is not int or x < 0 for x in vector):
            raise ValueError("Malformed ammunition counter")
    if s["personal"] != sum(s["shots"][5:]) or (not size and any(s["shots"] + s["flows"][4])):
        raise ValueError("Incorrect personal fire or disabled crew activity")
    for i, (opening, arrived, returned, player, crew, mounts) in enumerate(zip(*s["flows"])):
        if opening + arrived + returned - player - crew - mounts != s["stock"][i]:
            raise ValueError(f"Unbalanced {AMMO[i]} stock at step {s['step']}")
        if (i < 5 and (crew or player)) or (i >= 5 and mounts):
            raise ValueError(f"Incorrect recipient for {AMMO[i]}")
    arrivals = [0]*len(AMMO)
    for tick, kind, count in s["shipments"]:
        if not (0 <= kind < len(AMMO) and count > 0 and tick <= s["step"]):
            raise ValueError("Invalid orbital shipment")
        arrivals[kind] += count
    if arrivals != s["flows"][1]:
        raise ValueError("Delivery events and ledger differ")


def interval(before, after):
    changes = {name: diff(b, a) for name, a, b in zip(FLOW, before["flows"], after["flows"], strict=True)}
    changes["shots"] = diff(after["shots"], before["shots"])
    if (any(changes["opening"]) or any(min(v) < 0 for v in changes.values())
            or after["shipments"][:len(before["shipments"])] != before["shipments"]
            or any(after[k] < before[k] for k in ("empty", "losses", "arrivals", "repairs"))):
        raise ValueError("Cumulative counters reset during the run")
    # New arrivals carry no free personal ammunition. Retired slots can
    # account for a shortfall. Guard KP fire uses the common T-1 mount feed.
    for i in range(5, len(AMMO)):
        gap = before["carried"][i] + changes["crew"][i] - changes["shots"][i] - after["carried"][i]
        if gap < 0 or (gap and before["losses"] == after["losses"]):
            raise ValueError(f"Unbalanced personal {AMMO[i]} magazines")
    return changes


def check_window(record, row, data, cpu_edges):
    variant = row["build"]
    size = STAFF[variant]
    combat = row["case"] in ("ground", "air")
    field = row["case"] in ("mixed", "heavy")
    fixture, history = record["fixture"], record["samples"]
    if (record["variant"] != variant or record["ammo"] != AMMO or not record["cpu"]
            or len(history) != len(STEPS) or fixture["count"] != size):
        raise ValueError("Incorrect variant, ammunition, crew or samples")
    start, end = history[0], history[-1]
    if ([start["frame"], end["frame"]] != cpu_edges or start["step"] < fixture["step"]
            or end["engine"] - start["engine"] != 960 + end["paused"] or start["paused"]
            or (not combat and end["paused"]) or (combat and start["step"] != 60)):
        raise ValueError("Gameplay window does not match the two CPU boundaries")
    for state in [fixture, *history]:
        validate_state(state, size, bool(size) and variant != "Bsim", not combat)
    for offset, state in zip(STEPS, history):
        elapsed = state["clock"] - start["clock"]
        if (state["step"] - start["step"] != offset or abs(elapsed - (offset/60 if size else 0)) > .0001
                or state["storm"] != (row["case"] in ("ground", "heavy"))):
            raise ValueError(f"Unexpected tick, weather or director clock at {offset}")
    if combat:
        if [s["active"] for s in history] != [s["pool"] for s in data["samples"]] or end["active"] != row["n"]:
            raise ValueError("Controlled swarm count differs from the trial")
        # Stage 8's last combat sample includes the warmup. Field totals
        # already subtract their own opening counts.
        for key in ("shots", "killed"):
            amount = data["samples"][-1][key] - data["samples"][0][key]
            if amount <= 0:
                raise ValueError(f"No measured combat {key}")
            row["kills" if key == "killed" else key] = amount
    elif field:
        if start["active"] != row["live0"] or end["active"] != row["live1"]:
            raise ValueError("Field swarm count differs from the native window")
        # Only compare intermediate records at exact presented tick indices.
        # A draw may also contain zero or multiple physics steps.
        at = 0
        counts = {s["step"] - start["step"]: s["active"] for s in history}
        for frame in data["native"]["frames"]:
            at += frame[2]
            if at in counts and frame[3] + frame[4] != counts[at]:
                raise ValueError(f"Swarm frame mismatch at {at}")
    elif any(s["active"] for s in history):
        raise ValueError("Unexpected enemies in idle scene")
    for a, b in zip([fixture, *history], history):
        interval(a, b)
    return fixture, history


def vector(values):
    return "/".join(map(str, values))


def receipts(before, after):
    events = after["shipments"][len(before["shipments"]):]
    return json.dumps([[tick-before["step"], AMMO[k], qty] for tick, k, qty in events], separators=(",", ":"))


def tail(frames):
    # Match the minimum pool in stage8_tails. One worst frame is not a
    # supported 0.1% Low estimate. Never mix scenes, settings or builds.
    if len(frames) < 10000:
        return ""
    return 1e6/statistics.mean(sorted(frames)[-math.ceil(len(frames)*.001):])


def sample(path, variant, trace=False):
    row = stage8_report.get(path)
    if row["build"] != variant or "cpu" not in row or ("gpu" in row) != trace:
        raise ValueError(f"Incorrect build, CPU range or GPU capture: {path}")
    field = path.name.endswith("-field.json")
    data = json.loads(path.read_text())
    if field:
        log = path.with_name(path.name.removesuffix("-field.json")+".log").read_text()
        raw = [v[1] for v in data["native"]["frames"]]
    else:
        log = (path.parent/("battle.log" if row["case"] in ("air","ground") else "scene.log")).read_text()
        raw = stage8_report.line(log,"RAW_US")
    if any(x in log for x in ("ERROR:", "WARNING:", "still in use at exit", "leaked at exit", "SCRIPT ERROR")):
        raise ValueError(path)
    record = stage8_report.line(log, "CREW_MEASURE")
    fixture, history = check_window(record, row, data, stage8_report.line(log, "CPU_RANGE")[0])
    start, end = history[0], history[-1]
    measured, pre = interval(start, end), interval(fixture, start)
    ident = {k: row[k] for k in ("build", "tag", "quality", "case", "n", "key")}
    ammo, timeline = [], []
    for i, name in enumerate(AMMO):
        ammo.append(dict(**ident, ammo=name, opening=fixture["flows"][0][i], initial=fixture["stock"][i],
                         stock0=start["stock"][i], stock1=end["stock"][i], reserved0=start["reserved"][i],
                         reserved1=end["reserved"][i], carried0=start["carried"][i], carried1=end["carried"][i],
                         **{"pre_"+k: v[i] for k, v in pre.items() if k != "opening"},
                         **{k: v[i] for k, v in measured.items() if k != "opening"}))
    for tick, s in zip(STEPS, history):
        elapsed = interval(start, s)
        timeline.append(dict(**ident, tick=tick, step=s["step"], engine=s["engine"], frame=s["frame"],
                             active=s["active"], staff=s["count"], views=s["views"], storm=s["storm"],
                             losses=s["losses"]-start["losses"], arrivals=s["arrivals"]-start["arrivals"],
                             empty_person_s=s["empty"]-start["empty"], guard_shots=sum(elapsed["shots"]),
                             stock=vector(s["stock"]), carried=vector(s["carried"]), hmg=vector(s["guns"]),
                             **{k: vector(v) for k, v in elapsed.items() if k != "opening"}))
    row.update(machine=record["cpu"], warm_ticks=start["step"]-fixture["step"], step0=start["step"],
               step1=end["step"], paused_ticks=end["paused"], staff0=start["count"], staff1=end["count"],
               min_staff=min(s["count"] for s in history), max_staff=max(s["count"] for s in history),
               losses=end["losses"]-start["losses"], arrivals=end["arrivals"]-start["arrivals"],
               repairs=end["repairs"]-start["repairs"], last_shots=sum(measured["shots"]),
               personal_shots=sum(measured["shots"][5:]), guard_hmg_shots=measured["shots"][0],
               empty_person_s=end["empty"]-start["empty"], issued=sum(measured["crew"]),
               deliveries=sum(measured["arrived"]), returned=sum(measured["returned"]),
               issued_player=sum(measured["player"]), issued_mounts=sum(measured["mounts"]),
               opening=vector(fixture["stock"]), guns_initial=vector(fixture["guns"]),
               stock0=vector(start["stock"]), stock1=vector(end["stock"]),
               pre_shipments=receipts(fixture, start), shipments=receipts(start, end),
               tail_n=math.ceil(len(raw)*.001), low001=tail(raw), raw_path=str(path.relative_to(stage8.D)),
               _ammo=ammo, _timeline=timeline, _raw=raw)
    return row


def compare(d, rows, group):
    if not rows or len({x["machine"] for x in rows}) != 1:
        raise ValueError("Missing or mixed-host measurements")
    stage8_report.write_csv(d/(group+".csv"), [{k:v for k,v in x.items() if not k.startswith("_")} for x in rows])
    for name in ("ammo", "timeline"):
        stage8_report.write_csv(d/(group+"-"+name+".csv"), [v for x in rows for v in x["_"+name]])
    by = {}
    for x in rows:
        by.setdefault((x["case"],x["quality"],x["n"]),{}).setdefault(x["build"],[]).append(x)
    summary = []
    for (case,q,n), builds in by.items():
        for left,right in (("A","B0"), ("B0","B19"), ("A","B19"), ("B0","Bsim"), ("Bsim","B19"), ("B15","B19")):
            if left not in builds or right not in builds:
                continue
            one,two = builds[left],builds[right]
            if [x["key"] for x in one] != [x["key"] for x in two]:
                raise ValueError("Unpaired inputs")

            def same(*fields):
                return all(a[k] == b[k] for a,b in zip(one,two) for k in fields)

            flags = dict(same_setup=same("opening","guns_initial"), same_stock0=same("stock0"),
                         same_deliveries=same("pre_shipments","shipments"),
                         full_staff=all(x["min_staff"] == STAFF[x["build"]] and not x["losses"] for x in one+two),
                         ammo_available=all(not x["empty_person_s"] for x in one+two),
                         fire_observed=all(not STAFF[x["build"]] or x["last_shots"] or case not in ("air","mixed")
                                           for x in one+two))
            controlled = case not in ("mixed","heavy")
            comparable = (controlled and all(flags.values()) and len(one) >= 3
                          and not group.startswith("metal") and "Bsim" not in (left,right))
            base = dict(case=case, quality=q, n=n, source=left, dest=right, keys=len(one), controlled=controlled,
                        comparable=comparable, **flags)
            for metric in ("fps","low","p50","p95","p99","maximum","over33","over50","physics","cpu","rss","draws","prim","gpu"):
                if not all(metric in x for x in one+two):
                    continue
                a,b = ([x[metric] for x in lst] for lst in (one,two))
                v,w = statistics.median(a),statistics.median(b)
                summary.append(dict(**base, metric=metric, before=v,after=w,min0=min(a),max0=max(a),min1=min(b),max1=max(b),
                                    delta=w-v,pct=100*(w-v)/v if v else "",below30=metric in ("fps","low") and v>=30>w))
            pools = [[dt for row in side for dt in row["_raw"]] for side in (one,two)]
            v,w = map(tail, pools)
            summary.append(dict(**base, metric="low001", frames0=len(pools[0]), frames1=len(pools[1]),
                                before=v, after=w, delta=w-v if v and w else "", pct=100*(w-v)/v if v and w else ""))
    if summary:
        stage8_report.write_csv(d/(group+"-comparison.csv"),summary)


def verify_trace(folder, row):
    # oa_trace.Capture owns the temporary trace and XML. It publishes only
    # metal.json after the export and parsing have succeeded.
    report = folder/"metal.json"
    if report.resolve() != report or not report.is_file():
        raise ValueError(f"Unverified Metal output in {folder}")
    meta = json.loads(report.read_text())
    samples = meta["samples"]
    if not (len(samples) == meta["frames"] == row["gpu_frames"] and len(samples) >= 5
            and all(math.isfinite(x) and x >= 0 for x in samples)
            and statistics.median(samples) == meta["gpu_ms"] == row["gpu"]
            and statistics.mean(samples) == meta["mean_ms"]):
        raise ValueError(f"Inconsistent Metal samples in {folder}")
    review = folder/"metal-review.json"
    if review.exists():
        print("Metal scratch review required", review, flush=True)
    row["metal_review"] = review.exists()


def measure(d, group, quality=None):
    rows = []
    trace = group == "metal"
    manifest = d/(group+".json")
    done = json.loads(manifest.read_text()) if manifest.exists() else {}
    for index,(q,c,n,key,versions) in enumerate(cases(group)):
        if quality and q != quality:
            continue
        label = f"{q}_{c}_{n}_{key}"
        # Each member of a three-way comparison gets one turn in each
        # position. Reverse the order on alternate scenario/profile pairs.
        offset = (71,83,101).index(key) % len(versions)
        order = versions[offset:] + versions[:offset]
        for version in order[::-1] if index % 2 else order:
            k = version+"/"+label
            os.environ["ASTER_CREW"] = version
            field = c in ("mixed","heavy")
            tail_path = label+"-"+c+"-field.json" if field else label+"/result.json"
            fresh = k not in done
            if fresh:
                space(d, 18 if trace else 6)
                tag = group+"-"+str(time.time_ns())
                folder = d/version/tag
                if folder.exists() or folder.resolve() != folder:
                    raise ValueError(folder)
                # Retain stage 8's wait_for_idle and all native launch checks.
                stage8.trial(version,tag,q,c,n,key,trace=trace)
                path = folder/tail_path
            else:
                path = d/done[k]
                tag = path.relative_to(d/version).parts[0]
                if (path.resolve() != path or path != d/version/tag/tail_path
                        or not tag.startswith(group+"-") or not tag.removeprefix(group+"-").isdecimal()):
                    raise ValueError(path)
            row = sample(path,version,trace)
            if (row["quality"],row["case"],row["n"],row["key"],row["build"])!=(q,c,n,key,version):
                raise ValueError(path)
            if rows and rows[0]["machine"] != row["machine"]:
                raise ValueError("Host changed during the series")
            if trace:
                verify_trace(d/version/tag/(label+"-"+c+"-metal" if field else label), row)
            if fresh:
                done[k] = str(path.relative_to(d))
                tmp = manifest.with_suffix(".tmp")
                tmp.write_text(json.dumps(done,indent=2))
                tmp.replace(manifest)
            rows.append(row)
            print("ACCEPTED",k,round(row["fps"],2),round(row["low"],2),
                  "crew",row["min_staff"],"shots",row["last_shots"],flush=True)
    compare(d,rows,group+("-"+quality if quality else ""))


@contextmanager
def measurement_slot(groups):
    # The Metal suite runs several applications with short idle gaps. The
    # machine can look idle while an Instruments export is still in progress.
    sys.path.insert(0, str(ROOT/"scripts"))
    try:
        from oa_workspace import Workspace, lock, supervise, BUSY
    finally:
        sys.path.pop(0)
    expected = 6_100_000_000 if "build" in groups or "metal" in groups else 200_000_000
    registry = Workspace().registry
    registry.mkdir(parents=True, exist_ok=True)
    try:
        slot = lock(registry/"task-stage8.lock", os.O_CREAT | os.O_RDWR)
    except BlockingIOError:
        print("Release measurements busy (stage 8). No games launched.", file=sys.stderr)
        raise SystemExit(BUSY)
    if not os.environ.get("OA_RUN_ID") or not os.environ.get("OA_TASK_DIR"):
        # supervise restarts this script in a managed process group. Its
        # child reacquires the same slot before publishing any artifacts.
        os.close(slot)
        try:
            supervise("garrison", expected)
        except OSError as exc:
            if not str(exc).startswith("OA paused:"):
                raise
            print(exc, file=sys.stderr)
            raise SystemExit(BUSY)
        raise RuntimeError("Missing workspace supervisor")
    try:
        supervise("garrison", expected)
        yield
    finally:
        os.close(slot)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("series")
    cli.add_argument("groups",nargs="+",choices=("build","smoke","core","field","idle","limits","small","metal"))
    cli.add_argument("--reference",type=Path,default=REFERENCE)
    cli.add_argument("--quality",choices=("low","high"))
    args = cli.parse_args()
    if not args.series.isidentifier() or args.series in ("A","B") or (args.quality=="high" and "smoke" in args.groups):
        cli.error("Use a local series name. Smoke is a Low-only check")
    stage8.D = BASE/args.series
    if stage8.D.resolve() != stage8.D:
        cli.error("Use a local series directory without symlinks")
    with measurement_slot(args.groups):
        stage8.D.mkdir(parents=True,exist_ok=True)
        os.environ["TMPDIR"] = os.environ.get("OA_TASK_DIR", str(stage8.D))
        checked = False
        for group in args.groups:
            if group=="build":
                stage8.wait_for_idle()
                build(stage8.D,args.reference.resolve())
                checked = False
                continue
            if not checked:
                verify_export(stage8.D)
                checked = True
            measure(stage8.D,group,args.quality)
