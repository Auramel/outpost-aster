"""HQ-14. Isolated release harness. Never installs the measurement hooks in the game."""
import fcntl
import json
import os
from pathlib import Path
import sys
from collections import Counter

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests"))
import release_probe as probe
from hq9_report import report

OUT = ROOT / ".tools/tmp/hq14"
probe.OUT = OUT


def patch(path, before, after):
    src = path.read_text()
    if src.count(before) != 1:
        raise ValueError((path, before))
    path.write_text(src.replace(before, after))


def observe(project):
    field = project / "horde_field.gd"
    bug = project / "scripts/bug.gd"
    patch(field, '\tseed(key)\n', '\tget_tree().set_meta(&"hq14", self)\n\tseed(key)\n')
    patch(field, '\treleases.append(row)', '''	row.carried = bug.state == &"carried"
	row.phase = bug._phase
	if row.carried:
		row.carrier = bug.transport.get_instance_id()
	if bug is AsterFlyingBug:
		row.side = (bug as AsterFlyingBug)._turn_side
	if bug.kind == Kind.TRANSPORTER:
		_carriers[id] = bug
	releases.append(row)''')
    patch(field, '\t_cross(record, bug.global_position)', '''	if bug.kind == Kind.TRANSPORTER:
		_gate_pass(bug)
		_carriers.erase(id)
	_cross(record, bug.global_position)''')
    patch(field, 'func _native_tick() -> void:', '''func _native_tick() -> void:
	for id in _carriers:
		_gate_pass(_carriers[id])''')
    patch(field, '\t_clock_edge("end")', '''	_clock_edge("end")
	for id in _carriers:
		_gate_pass(_carriers[id])
	events.transport = _drops''')
    patch(field, '&"ram_approach"] and pos.z', '&"ram_approach", &"burrowing"] and pos.z')
    patch(field, 'var carry := 0', 'var carry := 0\n\tvar front_classes := [0,0,0,0]')
    patch(field, '\t\t\tsector.front += 1', '''			sector.front += 1
			var category := 1 if actor is AsterFlyingBug else 2 if actor.state == &"carried" else 3 if actor.state == &"burrowing" else 0
			front_classes[category] += 1''')
    patch(field, '"carried":carry,', '"front_classes":front_classes, "carried":carry,')
    patch(field, '"clock":assault.elapsed, "daylight":', '"outer_hp":game.outer_gate.hp, "inner_hp":game.gate.hp, "clock":assault.elapsed, "daylight":')
    field.write_text(field.read_text()+'''
var _carriers := {}
var _drops := []

func _gate_pass(bug: AsterBug) -> void:
	if bug.global_position.z > lines[-1]:
		return
	var row: Dictionary = live[bug.get_instance_id()].row
	if not row.has("gate"):
		row.gate = [assault.elapsed, (bug as AsterSpecialFlyer).has_passenger()]

func _drop14(bug: AsterBug, stun: float) -> void:
	_gate_pass_if_live(bug.transport)
	_drops.append([assault.elapsed, bug.transport.get_instance_id(), bug.get_instance_id(), stun, bug.global_position.z])

func _gate_pass_if_live(carrier: AsterBug) -> void:
	if _carriers.has(carrier.get_instance_id()):
		_gate_pass(carrier)

func _land14(bug: AsterBug) -> void:
	_drops.append([assault.elapsed, 0, bug.get_instance_id(), -1., bug.global_position.z])
''')
    # Both hooks are rare events outside normal movement. No polling of passenger state.
    patch(bug, '\ttransport = null\n\tstate = &"transport_fall"', '''	if get_tree().has_meta(&"hq14") and is_instance_valid(transport):
		get_tree().get_meta(&"hq14").call("_drop14", self, stun)
	transport = null
	state = &"transport_fall"''')
    patch(bug, '\t\tstate = &"transport_stun"', '''		state = &"transport_stun"
		if get_tree().has_meta(&"hq14"):
			get_tree().get_meta(&"hq14").call("_land14", self)''')
    for edge in ("start", "end"):
        token = f'\t_clock_edge("{edge}")'
        log = '\tprint("HQ14 '+edge+' ", JSON.stringify([assault.ground_counters(), assault._spacing.counters()]))'
        patch(field, token, log+'\n'+token if edge == "start" else token+'\n'+log)


def summary(base):
    log = base.with_suffix(".log")
    m = report(log)
    assert "ASTER BENCH release=true native=true" in log.read_text()
    if base.name.endswith(("-heavy", "-mixed")):
        d = json.loads(base.with_name(base.name+"-field.json").read_text())
        rows = d["releases"]
        ids = {x["id"] for x in rows}
        assert len(rows) == len(ids) == 1500
        w = d["native"]["window"]
        display = w["display"]
        assert display == w["end_display"] and display["valid"] and w["focused"] and not w["focus_losses"]
        assert display["hz"] == 60 and display["max_steps"] == 8 and display["time_scale"] == 1
        assert display["aa"] == 6 and display["scale"] == 1 and display["internal"] == [3440,1440]
        assert not display["cap"] and not display["vsync"] and display["render_loop"]
        assert d["native"]["driver"] == "metal" and d["native"]["renderer"] == "forward_plus"
        assert not d["meta"]["debug"] and d["meta"]["profile"] == 2
        assert abs(w["tick_error"]) < .01 and abs(d["native"]["gap"]["tick_error"]) < .01
        assert abs(w["start"]["clock"]-d["native"]["planned"][0]) < .14
        assert abs(w["end"]["clock"]-d["native"]["planned"][1]) < .14
        assert m["external"] > 0 and abs(m["clock_error_ms"]) < 100
        measured = d["samples"][slice(*w["sample_range"])]
        m.update(begin=w["start"]["clock"],end=w["end"]["clock"],key=d["meta"]["key"],
                 peak_ground=w["peak_ground"],peak_air=w["peak_flyers"])
        # Integrate actual time alive over the window. A final burst of area
        # damage can change losses without materially reducing the workload.
        def exposure(r):
            return max(0.,min(m["end"],r.get("death",m["end"])) - max(m["begin"],r["time"]))
        m["mean_live"] = round(sum(map(exposure,rows))/(m["end"]-m["begin"]),2)
        m["max_area"] = Counter(round(x["death"],3) for x in rows if x.get("area") and "death" in x).most_common(1)
        m["crossings"] = [sum(len(x["cross"]) > i for x in rows if not x["air"]) for i in range(len(d["meta"]["gates_z"]))]
        pending = {}
        drops = landed = emergency = 0
        for t, carrier, passenger, stun, z in d["events"]["transport"]:
            if carrier:
                pending[passenger] = (carrier in ids, abs(stun-.1) < .001)
                drops += int(carrier in ids and pending[passenger][1])
                emergency += int(carrier in ids and not pending[passenger][1])
            elif pending.pop(passenger, None) == (True, True) and z < d["meta"]["gates_z"][-1]:
                landed += 1
        m.update(kinds=dict(Counter(x["kind"] for x in rows)), gate=sum("gate" in x for x in rows),
                 loaded=sum("gate" in x and x["gate"][1] for x in rows), drops=drops, landed=landed,
                 emergency=emergency, passengers=sum("carrier" in x for x in rows), losses=d["losses"],
                 stuck=dict(Counter(x["kind"] for x in rows if x["stuck"])),
                 gates=[[w[k]["outer_hp"],w[k]["inner_hp"]] for k in ("start","end")],
                 intrusion=next((x[0] for x in d["transitions"] if x[1]["intrusion"]), None),
                 front_classes=[max(s["front_classes"][j] for s in measured) for j in range(4)],
                 peak_event=w["peak_event_live"])
        heavy = base.name.endswith("-heavy")
        expected = (dict(GROUND=1032, SHOOTER=263, CATAPULT=35, STORMCALLER=18, TANK=32, RAM=120)
                    if heavy else dict(GROUND=707, SHOOTER=165, CATAPULT=22, STORMCALLER=11,
                                       TANK=20, RAM=75, FLYER=260, KAMIKAZE=150,
                                       TRANSPORTER=60, THUNDERWING=30))
        assert m["kinds"] == expected and m["passengers"] == (0 if heavy else 60)
        counters = [json.loads(x.split(" ", 2)[2]) for x in log.read_text().splitlines() if x.startswith("HQ14 ")]
        if len(counters) == 2:
            for a,b in zip(*counters):
                # profile resets native counters after the start snapshot.
                zero = b.get("profiling",False)
                m.update({k:(v if zero else v-a[k]) for k,v in b.items()
                          if type(v) in (int,float) and k != "revision"})
    else:
        text = log.read_text().splitlines()
        result = json.loads(next(r for r in text if r.startswith("SIEGE TIMING approach ")).split(" ",3)[3])
        assert result["focused"] and not result["failed"]
        assert result["buffers"]["aa"] == 6 and result["buffers"]["internal"] == "(3440, 1440)"
    base.with_suffix(".summary").write_text(json.dumps(m,indent=2))
    print(json.dumps(m)[:750], flush=True)


if __name__ == "__main__":
    OUT.mkdir(exist_ok=True, parents=True)
    (OUT/"tmp").mkdir(exist_ok=True)
    os.environ["TMPDIR"] = str(OUT/"tmp")
    lock = (OUT/"lock").open("a")
    fcntl.flock(lock, fcntl.LOCK_EX)
    for arg in sys.argv[1:]:
        print(arg,flush=True)
        if arg.startswith("build:"):
            _,version,source = arg.split(":")
            probe.ROOT = ROOT if source == "current" else OUT/source
            probe.build(OUT/version, observe)
        elif arg.startswith("report:"):
            summary(OUT/arg.split(":")[1])
        else:
            version,label,case = arg.split(":")
            long = case == "long"
            if long:
                case = "heavy"
            status = probe.run(OUT/version,case,label,40 if long else 16,
                               field_seed=83 if long or label.endswith("k83") else 71)
            if status:
                raise RuntimeError(arg)
            summary(OUT/(label+"-"+case))
