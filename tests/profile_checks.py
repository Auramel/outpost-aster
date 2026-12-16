#!/usr/bin/env python3
"""Run the R5 source suite and optional PCK controls serially with disposable profiles."""
import argparse, csv, fcntl, os, re, shlex, subprocess, tempfile
from pathlib import Path

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("work",type=Path)
parser.add_argument("csv",type=Path)
parser.add_argument("--retry",action="store_true",help="Run only failed or timed out checks, keeping their prior rows")
parser.add_argument("--also",nargs="+",default=[],help="Include named controls on retry")
parser.add_argument("--a",type=Path)
parser.add_argument("--baseline-smoke",type=Path,help="Original smoke script for the baseline controls")
parser.add_argument("--b",type=Path)
opts = parser.parse_args()
out = opts.work.resolve()
out.mkdir(parents=True,exist_ok=True)
godot = os.environ.get("GODOT",str(root/".tools/Godot.app/Contents/MacOS/Godot"))
rows = []
retry = set()
if opts.retry:
    retry.update(opts.also)
    with opts.csv.open() as previous:
        for row in csv.DictReader(previous):
            if not re.search(r"-initial[0-9]*$",row["test"]) and (row["test"] in retry or int(row["exit"]) or row["first_error"].startswith(("SCRIPT ERROR","FAIL "))):
                retry.add(row["test"])
                initial = row["test"]+"-initial"
                names = {previous["test"] for previous in rows}
                row["test"] = initial
                index = 1
                while row["test"] in names:
                    index += 1
                    row["test"] = initial+str(index)
            row["exit"] = int(row["exit"])
            rows.append(row)
lock = open(Path(tempfile.gettempdir())/"outpost-aster-probe.lock","a")
fcntl.flock(lock,fcntl.LOCK_EX)

def check(name, spec, extra=(), headless=True, verbose=False, pack=None):
    if opts.retry and name not in retry:
        return
    cmd = [godot,"--path",str(root)]
    if headless and spec=="smoke":
        cmd.extend(["--fixed-fps","60"])
    if headless:
        cmd.append("--headless")
    if verbose:
        cmd.append("--verbose")
    if pack:
        cmd.extend(["--main-pack",str(pack.resolve())])
    if spec=="graphics":
        cmd.extend(["res://tests/graphics.tscn","--"])
    else:
        script = opts.baseline_smoke.resolve() if name=="smoke-A" and opts.baseline_smoke else root/"tests"/(spec+".gd")
        cmd.extend(["--script",str(script),"--","--automated"])
    cmd.extend(["--settings-file",str(temp/(name+".cfg")),*extra])
    path = out/(name+".log")
    with path.open("w") as log:
        try:
            code = subprocess.run(cmd,stdout=log,stderr=subprocess.STDOUT,cwd=root,timeout=1200 if spec=="smoke" else 360).returncode
        except subprocess.TimeoutExpired:
            code = 124
    data = path.read_text(errors="replace").splitlines()
    result = [s for s in data if re.match(r"^(ASTER (CHECKS|REVISION|GRAPHICS|SPECIAL|RED CANYON|POSE CHECKS|OCCLUSION|tactical|FIXTURES|SHELLS)|R4 |TURRET ART|FAUNA ART|SESSION done)",s)]
    errors = [s for s in data if s.startswith(("SCRIPT ERROR","ERROR:","FAIL "))]
    row = dict(test=name,exit=code,pass_lines=sum(s.startswith("PASS ") for s in data),
        result=" / ".join(result),errors=len(errors),first_error=next(iter(errors),""),
        warnings=sum(s.startswith("WARNING:") for s in data),verbose=verbose,
        command=shlex.join(cmd).replace(str(temp),"<profiles>").replace(str(out),"<out>").replace(str(root),"<project>").replace(godot,"$GODOT"))
    for kind in ["RefCounted","AudioStreamPlaybackWAV","AudioStreamWAV"]:
        row[kind] = sum("Leaked instance: "+kind+":" in s for s in data) if verbose else ""
    rows.append(row)
    with opts.csv.open("w",newline="",encoding="utf-8") as stream:
        writer=csv.DictWriter(stream,fieldnames=row,lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
    print(name,code,row["result"],row["errors"],row["first_error"],flush=True)

with tempfile.TemporaryDirectory(dir=out) as folder:
    temp = Path(folder)
    for spec in ["smoke","special_beetles","fauna_art","turret_art","red_canyon_access",
            "red_canyon_defenses","red_canyon_lights","revision_01","tactical_contours",
            "fortress_occlusion","stage2_fixtures","performance_contract"]:
        check(spec,spec,["--expired"] if spec=="performance_contract" else [])
    check("stage2_cost","stage2_cost",["--pose-hash","498821272","--shells"])
    for read in [False,True]:
        check("notes-read" if read else "notes-write","revision_map_notes",
            ["--map-notes-file",str(temp/"test.json")]+(["--read-notes"] if read else []))
    for uw in [False,True]:
        name="revision_02-"+("uw" if uw else "hd")
        check(name,"revision_02",["--capture-dir",str(out/name)]+(["--ultrawide"] if uw else []),headless=False)
    check("profiles","graphics",headless=False)
    check("frames","graphics",["--frames-only"],headless=False)
    for label,pack in [("A",opts.a),("B",opts.b)]:
        if not pack:
            continue
        check("smoke-"+label,"smoke",pack=pack)
        check("turrets-"+label,"turret_art",pack=pack,verbose=True)
        check("session-verbose-"+label,"session_probe",["--soak","5"],False,True,pack)
raise SystemExit(int(any(r["exit"] or r["first_error"].startswith(("SCRIPT ERROR","FAIL ")) for r in rows if not re.search(r"-initial[0-9]*$",r["test"]))))
