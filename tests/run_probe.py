#!/usr/bin/env python3
"""Run one Metal probe at a time, optionally on an earlier export's resource pack."""
import argparse, fcntl, json, os, pathlib, subprocess, sys, tempfile, time
from pathlib import Path
root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument("output", type=Path)
parser.add_argument("--godot", default=os.environ.get("GODOT",str(root/".tools/Godot.app/Contents/MacOS/Godot")))
parser.add_argument("--pack")
parser.add_argument("--script",default="render_probe.gd")
parser.add_argument("--timeout",type=float,default=300)
parser.add_argument("--legacy-profile",action="store_true")
switch = sys.argv.index("--") if "--" in sys.argv else len(sys.argv)
args = parser.parse_args(sys.argv[1:switch])
params = sys.argv[switch+1:]
lock = open(Path(tempfile.gettempdir()) / "outpost-aster-probe.lock","a")
fcntl.flock(lock, fcntl.LOCK_EX)
args.output.parent.mkdir(exist_ok=True,parents=True)
script = root/"tests"/args.script
cmd = [args.godot,"--path",str(root),"--disable-vsync"]
if args.pack:
    cmd.extend(["--main-pack",str(Path(args.pack).resolve())])
if args.legacy_profile:
    cmd.append("--profiling")
cmd.extend(["--script",str(script),"--","--automated",*params])
with args.output.with_suffix(".log").open("w") as log:
    begin=time.monotonic()
    p=subprocess.Popen(cmd,stdout=log,stderr=subprocess.STDOUT,cwd=root)
    rss=[]
    try:
        while p.poll() is None:
            now=time.monotonic()-begin
            if now>args.timeout:
                raise TimeoutError(args.output)
            # One sample every two seconds, outside the engine.
            value=subprocess.run(["ps","-o","rss=","-p",str(p.pid)],capture_output=True,text=True).stdout.strip()
            if value.isdigit():
                rss.append([round(now,3),round(int(value)/1024,2)])
            try:
                p.wait(timeout=2)
            except subprocess.TimeoutExpired:
                continue
    finally:
        if p.poll() is None:
            p.terminate()
            p.wait()
lines=args.output.with_suffix(".log").read_text().splitlines()
records=[json.loads(line[len("ASTER RESULT "):]) for line in lines if line.startswith("ASTER RESULT ")]
errors=[line for line in lines if line.startswith(("ERROR:","SCRIPT ERROR","FAIL "))]
data={"runs":records,"rss_mib":rss,"duration":round(time.monotonic()-begin,3),"status":p.returncode,"errors":errors,"command":cmd}
args.output.with_suffix(".json").write_text(json.dumps(data,ensure_ascii=False,indent=1)+"\n")
print(args.output.name,p.returncode,errors[:2],[(round(row["fps"],2),row["shots"],row["end"]["active"]) for row in records],flush=True)
sys.exit(p.returncode or int(bool(errors)))
