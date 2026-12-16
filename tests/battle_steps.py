#!/usr/bin/env python3
"""Compare light at identical simulation ticks. Keep this out of real-time telemetry."""
import argparse, csv, hashlib, json, os, subprocess
from pathlib import Path
from profile_r5 import cases

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("work",type=Path)
parser.add_argument("out",type=Path)
parser.add_argument("--a",type=Path,required=True)
parser.add_argument("--b",type=Path,required=True)
opts = parser.parse_args()
opts.work.mkdir(exist_ok=True,parents=True)
root = Path(__file__).resolve().parents[1]
probe = opts.work.resolve()/"battle_steps.gd"
source = (root/"tests/render_probe.gd").read_text()
anchor = '\tif "--front-matrix" in args:\n'
if source.count(anchor)!=1:
    raise ValueError("Check render_probe.gd formation setup")
source = source.replace(anchor,'\tif "--battle-steps" in args:\n\t\tawait _battle_steps()\n\t\treturn\n'+anchor)
probe.write_text(source+'''
func _battle_steps() -> void:
	var tick := Engine.get_physics_frames()
	for step in range(4801):
		if Engine.get_physics_frames() != tick + step:
			printerr("FAIL skipped physics step ",step)
			return
		var units := PackedInt64Array()
		var roster: Array = game.assault.enemies
		for bug: AsterBug in roster:
			units.append(hash([bug.kind,bug.state,bug.hp,bug.global_transform,bug.velocity]))
		var choices := PackedInt32Array()
		for turret: AsterTurret in game.turrets:
			choices.append(roster.find(turret.target) if is_instance_valid(turret.target) else -1)
		var row := [step,roster.size(),hash(units),hash(choices),hash(_mount_totals().values())]
		row.append_array(_shots())
		print("ASTER STEP ",JSON.stringify(row))
		if step < 4800:
			await physics_frame
''')
flags = [f for f in cases["light"] if f!="--target-viewport"]
columns = ["step","actors","units","choices","mounts","T1","T2","T3","T4","T5"]

def sample(label,pack):
    path = opts.work/("battle-"+label+".log")
    with path.open("w") as log:
        subprocess.run([os.environ["GODOT"],"--headless","--path",str(root),"--main-pack",str(pack.resolve()),
            "--fixed-fps","60","--script",str(probe),"--","--automated",*flags,"--placement","--battle-steps"],
            check=True,stdout=log,stderr=subprocess.STDOUT,timeout=360)
    lines = path.read_text().splitlines()
    result = [json.loads(line[len("ASTER STEP "):]) for line in lines if line.startswith("ASTER STEP ")]
    errors = [line for line in lines if line.startswith(("FAIL ", "SCRIPT ERROR"))]
    if errors or [row[0] for row in result]!=list(range(4801)) or result[0][1]!=120:
        raise ValueError(f"{path}: {len(result)} rows, {errors[:1]}")
    print(label,hashlib.sha256(json.dumps(result).encode()).hexdigest(),result[1200],result[-1],flush=True)
    return result

runs = {"A":sample("A",opts.a),"B":sample("B",opts.b)}
if runs["A"]!=runs["B"]:
    runs["A2"] = sample("A2",opts.a)
    runs["B2"] = sample("B2",opts.b)
opts.out.mkdir(exist_ok=True,parents=True)
with (opts.out/"battle_steps.csv").open("w",newline="") as out:
    table = csv.writer(out,lineterminator="\n")
    table.writerow(["pack",*columns])
    for name,rows in runs.items():
        table.writerows([name,*row] for row in rows)
for name,rows in runs.items():
    if name!="A":
        print(name,"first unequal step",{key:next((a[0] for a,b in zip(runs["A"],rows) if a[i]!=b[i]),None)
            for i,key in enumerate(columns)})
if runs["A"]!=runs["B"]:
    raise SystemExit("Battle trajectories differ. Compare repeated controls before attributing the result.")
